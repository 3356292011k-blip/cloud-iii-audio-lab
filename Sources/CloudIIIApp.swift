import SwiftUI
import AVFoundation

@MainActor final class AudioController: ObservableObject {
    private var ignoreSelection = false
    @Published var preset: EffectPreset = .natural {
        didSet { if preset != oldValue && !ignoreSelection { switchPreset() } }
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
    @Published var selected: AudioObjectID = 0
    @Published var preparing = false
    @Published var active = false
    @Published var status = "连接耳机后，开启系统音频处理"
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
        selected = devices.first?.id ?? 0
        writeState("idle")
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
    }
    func refresh() {
        guard !active, !preparing else { return }
        devices = headphoneDevices()
        if !devices.contains(where: { $0.id == selected }) { selected = devices.first?.id ?? 0 }
    }
    func start() {
        guard !active, !preparing, let device = devices.first(where: { $0.id == selected }) else { return }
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
        guard let pipeline else { return }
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
    func stopDemo() { player?.stop() }
}

struct ContentView: View {
    @StateObject private var audio = AudioController()
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(systemName: "headphones").font(.system(size: 34, weight: .light)).foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cloud III Audio Lab").font(.system(size: 25, weight: .semibold))
                    Text("原生音效 · 可选 DTS 核心 · macOS 实验版").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text("实验版").font(.caption.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.red.opacity(0.12)).clipShape(Capsule())
            }
            if audio.preset == .dts && !audio.runtimeReady {
                VStack(alignment: .leading, spacing: 8) {
                    Text("首次准备运行环境").font(.headline)
                    Text("导入 NGENUITY Legacy 2.39.0.0 安装器；应用会校验文件并从官方构建源下载 Wine。只需准备一次，无需保留项目文件夹。")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Link("下载指定官方安装器", destination: URL(string: "https://files.hyperx.com/software-installers/Ngenuity_Installer/HyperX_NGENUITY_Installer_2.39.0.0.exe")!)
                        Button(audio.setupBusy ? "正在准备…" : "导入官方安装器") { audio.setupRuntime() }
                            .disabled(audio.setupBusy)
                        if audio.setupBusy { ProgressView().controlSize(.small) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Picker("耳机", selection: $audio.selected) {
                        if audio.devices.isEmpty { Text("未发现 Cloud III USB 声卡").tag(AudioObjectID(0)) }
                        ForEach(audio.devices) { device in Text(device.name).tag(device.id) }
                    }.disabled(audio.active || audio.preparing)
                    Button { audio.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(audio.active || audio.preparing).help("重新检测耳机")
                }
                Picker("音效", selection: $audio.preset) {
                    ForEach(EffectPreset.allCases) { preset in Text(preset.title).tag(preset) }
                }
                Text(audio.preset.detail).font(.caption).foregroundStyle(.secondary)
                if audio.preset.toneControl {
                    HStack {
                        Text("效果强度").foregroundStyle(.secondary)
                        Slider(value: $audio.amount, in: 0...1)
                        Text("\(Int(audio.amount * 100))%").monospacedDigit().frame(width: 38)
                    }
                }
                if audio.preset == .surround {
                    HStack {
                        Text("声源方向").foregroundStyle(.secondary)
                        Slider(value: $audio.angle, in: -180...180)
                        Text("\(Int(audio.angle))°").monospacedDigit().frame(width: 44)
                    }
                }
                HStack(spacing: 9) {
                    Circle().fill(audio.active ? Color.green : Color.secondary.opacity(0.4)).frame(width: 7, height: 7)
                    Text(audio.status).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if audio.preparing { ProgressView().controlSize(.small) }
                }
                HStack {
                    Text("输出音量").foregroundStyle(.secondary)
                    Slider(value: $audio.gain, in: 0...1)
                    Text("\(Int(audio.gain * 100))%").monospacedDigit().frame(width: 38, alignment: .trailing)
                }
                Button {
                    if audio.active || audio.preparing { audio.stop() } else { audio.start() }
                } label: {
                    Label(audio.active ? "关闭音效，恢复原声" : (audio.preparing ? "取消" : "开启所选音效"),
                          systemImage: audio.active ? "stop.fill" : "waveform")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }.buttonStyle(.borderedProminent).tint(.red).disabled(audio.devices.isEmpty || (!audio.active && audio.preset == .dts && !audio.runtimeReady) || (!audio.active && audio.setupBusy))
                Text(audio.detail).font(.caption).foregroundStyle(.secondary)
            }.padding(18).background(.quaternary.opacity(0.45)).clipShape(RoundedRectangle(cornerRadius: 14))
            if !RuntimeSetup.isStandalone {
            HStack {
                Text("试听对比").font(.subheadline.weight(.medium))
                Spacer()
                Button("空间关闭") { audio.demo(false) }
                Button("DTS 空间开启") { audio.demo(true) }
                Button { audio.stopDemo() } label: { Image(systemName: "stop.fill") }.help("停止试听")
            }
            }
            Text("开启时切换到所选耳机，关闭后恢复原输出。处理会增加播放延迟；暂不提供原生 7.1 输入及完整设备管理。音频仅在本机处理。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(26).frame(width: 570)
        .onDisappear { audio.stop(); audio.stopDemo() }
        .onAppear {
            if CommandLine.arguments.contains("--smoke-live") {
                if let flag = CommandLine.arguments.firstIndex(of: "--preset"), flag + 1 < CommandLine.arguments.count,
                   let raw = Int(CommandLine.arguments[flag + 1]), let preset = EffectPreset(rawValue: raw) { audio.preset = preset }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { audio.start() }
                if CommandLine.arguments.contains("--smoke-switch") {
                    for (index, preset) in EffectPreset.allCases.enumerated() where index > 0 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + Double(index * 5)) { audio.preset = preset }
                    }
                    for (offset, preset) in [(7.0, EffectPreset.voice), (7.03, .bass), (7.06, .music)] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + offset) { audio.preset = preset }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 53) { audio.preset = .natural }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { audio.stop() }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 35) { audio.stop() }
                }
            }
        }
    }
}

@main struct CloudIIIApp: App {
    init() { signal(SIGPIPE, SIG_IGN) }
    var body: some Scene {
        WindowGroup { ContentView() }
            .windowResizability(.contentSize)
            .commands { CommandGroup(replacing: .newItem) {} }
    }
}
