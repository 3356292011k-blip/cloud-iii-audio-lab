import SwiftUI
import AVFoundation

@MainActor final class AudioController: ObservableObject {
    private var ignoreSelection = false
    @Published var preset: EffectPreset = .natural {
        didSet { if preset != oldValue && !ignoreSelection { switchPreset() } }
    }
    @Published var tuning = TuningLibrary.load() {
        didSet {
            if tuning.gains != oldValue.gains { applyTuning() }
            tuning.persist()
        }
    }
    @Published var comparingOriginal = false { didSet { applyTuning() } }
    private func applyTuning() {
        pipeline?.setEQ(tuning.gains, bypass: comparingOriginal)
        pending?.setEQ(tuning.gains, bypass: comparingOriginal)
    }
    @Published var amount: Float = 0.65 { didSet { pipeline?.setAmount(amount); pending?.setAmount(amount) } }
    @Published var angle: Float = 0 { didSet { pipeline?.setAngle(angle); pending?.setAngle(angle) } }
    @Published var setupBusy = false
    @Published var runtimeReady = !RuntimeSetup.isStandalone || RuntimeSetup.isReady
    func setupRuntime() {
        let panel = NSOpenPanel()
        panel.title = "选择官方 NGENUITY Legacy 2.39.0.0 安装器"
        panel.message = "仅在本机读取安装器，不执行 Windows 安装程序。请自行从 HyperX 取得软件并确认适用许可。"
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setupBusy = true
        status = "正在校验并准备运行环境，首次下载约 226 MB…"
        Task {
            do {
                try await Task.detached { try RuntimeSetup.install(installer: url) }.value
                runtimeReady = RuntimeSetup.isReady
                status = "运行环境已准备好，可以开启 DTS"
                if active { switchPreset() }
            } catch { status = "准备失败：\(error.localizedDescription)" }
            setupBusy = false
        }
    }
    @Published var devices = headphoneDevices()
    @Published var showOtherOutputs = false {
        didSet { refresh() }
    }
    var availableOutputs: [HeadphoneDevice] {
        showOtherOutputs ? devices : devices.filter(\.isPrimary)
    }
    var selectedDevice: HeadphoneDevice? { availableOutputs.first { $0.id == selected } }
    @Published var selected: AudioObjectID = 0
    @Published var windowVisible = true
    func spectrumLevels() -> [Float] {
        guard active else { return [] }
        return pipeline?.spectrumLevels() ?? []
    }
    var canToggle: Bool {
        active || preparing || (selectedDevice != nil && !setupBusy &&
            (preset != .dts || (runtimeReady && selectedDevice?.isPrimary == true)))
    }
    func toggleEffects() {
        guard canToggle else { return }
        if active || preparing { stop() } else { start() }
    }
    @Published var preparing = false
    @Published var active = false
    @Published var status = "准备就绪，选择音效后开启"
    @Published var gain: Float = 1.0 { didSet {
        if let pipeline { pipeline.setGain(gain * (pending == nil ? 1 : 1 - mixFraction)) }
        if let pending { pending.setGain(gain * mixFraction) }
    } }
    @Published var detail = "48 kHz · 双声道"
    private var pipeline: AudioPipeline?
    private var pending: AudioPipeline?
    private var transition: Timer?
    private var mixFraction: Float = 0
    private var timer: Timer?
    private var started = Date()
    private var player: AVAudioPlayer?

    init() {
        selected = preferredOutput
        writeState("idle")
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
    }
    private var preferredOutput: AudioObjectID {
        let current = defaultOutput()
        let primary = availableOutputs.filter(\.isPrimary)
        return primary.first(where: { $0.id == current })?.id
            ?? primary.first(where: { $0.connection == .cloudIII })?.id
            ?? primary.first?.id ?? 0
    }
    func refresh() {
        guard !AudioPipeline.captureStartPending else { return }
        let available = headphoneDevices()
        if devices != available { devices = available }
        guard !active, !preparing else { return }
        if selectedDevice == nil { selected = preferredOutput }
    }
    func start() {
        guard !active, !preparing else { return }
        refresh()
        guard let device = selectedDevice else { return }
        preparing = true; status = "正在准备" + preset.title + "…"
        writeState("preparing")
        do {
            let instance = try AudioPipeline(device: device, gain: 0, preset: preset)
            pipeline = instance
            instance.setAngle(angle)
            instance.onReady = { [weak self, weak instance] in
                guard let self, let instance, self.pipeline === instance else { return }
                self.preparing = false; self.active = true; self.started = Date()
                self.status = self.preset.title + "已开启"
                instance.setAmount(self.amount)
                self.fadeIn(instance)
                self.writeState("active")
                self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.updateStats() } }
            }
            instance.onFailure = { [weak self, weak instance] message in
                guard let self, self.pipeline === instance else { return }
                self.stop(); self.status = message
                self.writeState("error", message)
            }
            try instance.prepare()
            applyTuning()
        } catch { stop(); status = error.localizedDescription; writeState("error", status) }
    }
    func stop() {
        transition?.invalidate(); transition = nil
        mixFraction = 0
        timer?.invalidate(); timer = nil
        pending?.stop(); pending = nil
        pipeline?.stop(); pipeline = nil
        preparing = false; active = false
        status = "音效已关闭，恢复原声"
        detail = "48 kHz · 双声道"
        writeState("idle")
    }
    private func fadeIn(_ instance: AudioPipeline) {
        var step = 0
        let expected = ObjectIdentifier(instance)
        transition = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, let current = self.pipeline, ObjectIdentifier(current) == expected, self.pending == nil else { timer.invalidate(); return }
                step += 1
                current.setGain(self.gain * min(1, Float(step) / 10))
                if step >= 10 { timer.invalidate(); self.transition = nil }
            }
        }
    }
    private func switchPreset() {
        guard active || preparing else { return }
        guard active, let current = pipeline else { stop(); start(); return }
        transition?.invalidate(); transition = nil
        mixFraction = 0
        pending?.stop(); pending = nil
        current.setGain(gain)
        preparing = false
        guard preset != current.preset else { status = current.preset.title + "已开启"; return }
        if preset == .dts && !current.device.isPrimary {
            cancelSwitch("当前设备可使用原生音效，DTS 空间需使用飓风三。")
            return
        }
        if preset == .dts && !runtimeReady {
            status = "请先准备 DTS 运行环境；当前音效继续播放"
            return
        }
        preparing = true
        status = "正在切换到" + preset.title + "…"
        do {
            let next = try AudioPipeline(device: current.device, gain: 0, preset: preset)
            pending = next
            next.setAngle(angle)
            next.onReady = { [weak self, weak next] in
                guard let self, let next, self.pending === next else { return }
                next.setAmount(self.amount)
                self.crossfade(from: current, to: next)
            }
            next.onFailure = { [weak self, weak next] message in
                guard let self, let next else { return }
                if self.pending === next { self.cancelSwitch(message) }
                else if self.pipeline === next { self.stop(); self.status = message; self.writeState("error", message) }
            }
            try next.prepare()
            applyTuning()
            writeState("switching")
        } catch { cancelSwitch(error.localizedDescription) }
    }
    private func cancelSwitch(_ message: String) {
        transition?.invalidate(); transition = nil
        mixFraction = 0
        pending?.stop(); pending = nil
        preparing = false
        if let pipeline {
            pipeline.setGain(gain)
            ignoreSelection = true; preset = pipeline.preset; ignoreSelection = false
            status = "切换未完成，保留当前音效：" + message
            writeState("active", status)
        }
    }
    private func crossfade(from current: AudioPipeline, to next: AudioPipeline) {
        var warmup = 0, step = 0
        let expectedCurrent = ObjectIdentifier(current), expectedNext = ObjectIdentifier(next)
        transition = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, let next = self.pending, let current = self.pipeline,
                      ObjectIdentifier(current) == expectedCurrent, ObjectIdentifier(next) == expectedNext else { timer.invalidate(); return }
                if HSFrameCount(next.output) < 2048 || !next.levelReady {
                    warmup += 1
                    if warmup > 100 { self.cancelSwitch("新音效未返回音频") }
                    return
                }
                step += 1
                let fraction = min(1, Float(step) / 16)
                self.mixFraction = fraction
                current.setGain(self.gain * (1 - fraction))
                next.setGain(self.gain * fraction)
                if fraction == 1 {
                    timer.invalidate(); self.transition = nil
                    next.inheritOutputHistory(from: current)
                    self.pipeline = next; self.pending = nil
                    next.onReady = nil
                    self.mixFraction = 0
                    current.stop()
                    self.preparing = false; self.started = Date()
                    self.status = next.preset.title + "已开启"
                    self.writeState("active")
                }
            }
        }
    }

    private func writeState(_ state: String, _ message: String = "") {
        let record: [String: Any] = ["state": state, "message": message,
                                     "pid": ProcessInfo.processInfo.processIdentifier,
                                     "preset": pipeline?.preset.rawValue ?? preset.rawValue,
                                     "requested_preset": preset.rawValue,
                                     "timestamp": Date().timeIntervalSince1970]
        if let data = try? JSONSerialization.data(withJSONObject: record, options: .prettyPrinted) {
            try? data.write(to: researchRoot.appendingPathComponent("Evidence/app-state.json"), options: .atomic)
            let events = researchRoot.appendingPathComponent("Evidence/app-events-\(ProcessInfo.processInfo.processIdentifier).jsonl")
            if !FileManager.default.fileExists(atPath: events.path) { FileManager.default.createFile(atPath: events.path, contents: nil) }
            if let file = try? FileHandle(forWritingTo: events), let compact = try? JSONSerialization.data(withJSONObject: record) {
                defer { try? file.close() }
                _ = try? file.seekToEnd(); try? file.write(contentsOf: compact + Data([10]))
            }
        }
    }
    private func updateStats() {
        guard !AudioPipeline.captureStartPending, let pipeline else { return }
        if !headphoneDevices().contains(pipeline.device) { stop(); status = "耳机已断开，已恢复原声"; return }
        if defaultOutput() != pipeline.device.id { stop(); status = "系统输出已切换，已关闭音效"; writeState("error", status); return }
        let captured = HSFrameCount(pipeline.input), processed = HSFrameCount(pipeline.output)
        let stats: [String: Any] = ["captured_frames": captured, "processed_frames": processed,
                                  "preset": pipeline.preset.rawValue, "source_position": pipeline.sourcePosition,
                                  "matching_gain_db": pipeline.matchingGainDB, "peak_ceiling_db": -1,
                                  "input_dropped": HSDroppedFrames(pipeline.input),
                                  "output_dropped": HSDroppedFrames(pipeline.output),
                                  "uptime_seconds": Date().timeIntervalSince(started)]
        if let data = try? JSONSerialization.data(withJSONObject: stats, options: .prettyPrinted) {
            try? data.write(to: researchRoot.appendingPathComponent("Evidence/app-live-stats.json"))
        }
        detail = "48 kHz · 双声道 · 已处理 \(Int(Double(processed) / 48000)) 秒"
        if captured == 0, Date().timeIntervalSince(started) > 15 {
            status = "等待系统音频；若正在播放仍无声，请检查系统音频录制权限"
        } else if captured > 48000, processed == 0 {
            stop(); status = "音效处理未返回音频，已恢复原声"; writeState("error", status)
        } else if captured > 0, !preparing {
            status = pipeline.preset.title + "已开启"
        }
    }
    func demo(_ enabled: Bool) {
        do {
            player?.stop()
            player = try AVAudioPlayer(contentsOf: researchRoot.appendingPathComponent(enabled ? "Outputs/demo-on.wav" : "Outputs/demo-off.wav"))
            player?.volume = 0.7
            player?.play()
        } catch { status = "试听文件无法打开：\(error.localizedDescription)" }
    }
    var bassVisualLevel: Double {
        guard active, preset == .subBass, pipeline?.preset == .subBass else { return 0 }
        return pipeline?.bassVisualLevel ?? 0
    }
    var visualSourceAngle: Double {
        guard pipeline?.preset.binaural == true, let position = pipeline?.sourcePosition, position.count == 3 else { return 0 }
        return atan2(Double(position[0]), -Double(position[2])) * 180 / .pi
    }
    func stopDemo() { player?.stop() }
}

#if !UI_PREVIEW
@MainActor final class AudioLabAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let audio = AudioController()
    private var window: NSWindow?
    private var quickControls: MenuBarControls?
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let path = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: path) { NSApp.applicationIconImage = icon }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 740),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Cloud III Audio Lab"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 1060, height: 650)
        window.contentView = NSHostingView(rootView: ContentView(audio: audio))
        window.setContentSize(NSSize(width: 1180, height: 740))
        if !window.setFrameUsingName("CloudIIIAudioLab.MainWindow") { window.center() }
        window.setFrameAutosaveName("CloudIIIAudioLab.MainWindow")
        window.delegate = self
        self.window = window
        quickControls = MenuBarControls(audio: audio) { [weak self] in self?.showWindow() }
        showWindow()
    }
    private func showWindow() {
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        audio.windowVisible = window?.occlusionState.contains(.visible) == true
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        audio.stopDemo()
        sender.orderOut(nil)
        return false
    }
}

@main struct CloudIIIApp: App {
    @NSApplicationDelegateAdaptor(AudioLabAppDelegate.self) private var delegate
    init() { signal(SIGPIPE, SIG_IGN) }
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .newItem) {}
                CommandGroup(replacing: .appSettings) {}
            }
    }
}
#endif
