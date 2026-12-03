import SwiftUI
import AVFoundation

@MainActor final class AudioController: ObservableObject {
    @Published var devices = headphoneDevices()
    @Published var selected: AudioObjectID = 0
    @Published var preparing = false
    @Published var active = false
    @Published var status = "连接耳机后，开启系统音频处理"
    @Published var gain: Float = 0.7 { didSet { if let pipeline { HSSetGain(pipeline.output, gain) } } }
    @Published var detail = "48 kHz · 双声道"
    private var pipeline: AudioPipeline?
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
        preparing = true; status = "正在准备 DTS 音效…"
        writeState("preparing")
        do {
            let instance = try AudioPipeline(device: device, gain: gain)
            pipeline = instance
            instance.onReady = { [weak self, weak instance] in
                guard let self, let instance, self.pipeline === instance else { return }
                self.preparing = false; self.active = true; self.started = Date()
                self.status = "DTS 空间处理已开启"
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
        timer?.invalidate(); timer = nil
        pipeline?.stop(); pipeline = nil
        preparing = false; active = false
        status = "DTS 已关闭，恢复原声"
        detail = "48 kHz · 双声道"
        writeState("idle")
    }
    private func writeState(_ state: String, _ message: String = "") {
        let record: [String: Any] = ["state": state, "message": message,
                                     "pid": ProcessInfo.processInfo.processIdentifier,
                                     "timestamp": Date().timeIntervalSince1970]
        if let data = try? JSONSerialization.data(withJSONObject: record, options: .prettyPrinted) {
            try? data.write(to: researchRoot.appendingPathComponent("Evidence/app-state.json"), options: .atomic)
        }
    }
    private func updateStats() {
        guard let pipeline else { return }
        if !headphoneDevices().contains(pipeline.device) { stop(); status = "耳机已断开，已恢复原声"; return }
        if defaultOutput() != pipeline.device.id { stop(); status = "系统输出已切换，已关闭 DTS"; return }
        let captured = HSFrameCount(pipeline.input), processed = HSFrameCount(pipeline.output)
        let stats: [String: Any] = ["captured_frames": captured, "processed_frames": processed,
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
            stop(); status = "音效处理未返回音频，已恢复原声"
        } else if captured > 0 {
            status = "DTS 空间处理已开启"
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
                    Text("官方 DTS 处理核心 · macOS 实验版").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text("实验版").font(.caption.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.red.opacity(0.12)).clipShape(Capsule())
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
                    Label(audio.active ? "关闭 DTS，恢复原声" : (audio.preparing ? "取消" : "开启 DTS 系统音效"),
                          systemImage: audio.active ? "stop.fill" : "waveform")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }.buttonStyle(.borderedProminent).tint(.red).disabled(audio.devices.isEmpty)
                Text(audio.detail).font(.caption).foregroundStyle(.secondary)
            }.padding(18).background(.quaternary.opacity(0.45)).clipShape(RoundedRectangle(cornerRadius: 14))
            HStack {
                Text("试听对比").font(.subheadline.weight(.medium))
                Spacer()
                Button("空间关闭") { audio.demo(false) }
                Button("DTS 空间开启") { audio.demo(true) }
                Button { audio.stopDemo() } label: { Image(systemName: "stop.fill") }.help("停止试听")
            }
            Text("开启时切换到所选耳机，关闭后恢复原输出。处理会增加播放延迟；暂不提供原生 7.1 输入及完整设备管理。音频仅在本机处理。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(26).frame(width: 570)
        .onDisappear { audio.stop(); audio.stopDemo() }
        .onAppear {
            if CommandLine.arguments.contains("--smoke-live") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { audio.start() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 35) { audio.stop() }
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
