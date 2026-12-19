import SwiftUI
import Combine

@MainActor struct LiveSpectrum: View {
    @ObservedObject var audio: AudioController
    let visible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if visible && audio.active && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0/30)) { _ in
                let levels = audio.spectrumLevels()
                Canvas { context, size in
                    guard !levels.isEmpty else { return }
                    let step = size.width / CGFloat(levels.count)
                    let width = min(4, step * 0.58)
                    for (i, value) in levels.enumerated() {
                        let h = max(2, CGFloat(value)*size.height)
                        let rect = CGRect(x: (CGFloat(i)+0.5)*step-width/2, y: (size.height-h)/2, width: width, height: h)
                        context.fill(Path(roundedRect: rect, cornerRadius: width/2),
                                     with: .color(.blue.opacity(0.23 + Double(value)*0.75)))
                    }
                }
            }.accessibilityHidden(true).allowsHitTesting(false)
        }
    }
}

@MainActor final class MenuBarControls: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let audio: AudioController
    private var subscription: AnyCancellable?

    init(audio: AudioController, showWindow: @escaping () -> Void) {
        self.audio = audio
        super.init()
        popover.behavior = .transient
        popover.animates = false
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        subscription = audio.$active.removeDuplicates().sink { [weak self] active in
            let label = active ? "Cloud III · 音效已开启" : "Cloud III · 音效已关闭"
            let icon = NSImage(systemSymbolName: active ? "waveform" : "headphones", accessibilityDescription: label)
            icon?.isTemplate = true
            self?.item.button?.image = icon
            self?.item.button?.toolTip = label
        }
        let panel = QuickPanel(audio: audio) { [weak self] in
            self?.popover.close()
            showWindow()
        }
        let host = NSHostingController(rootView: panel)
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        popover.contentViewController = host
    }

    @objc private func togglePanel() {
        if popover.isShown { popover.close(); return }
        guard let button = item.button else { return }
        audio.refresh()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
}

@MainActor struct QuickPanel: View {
    @ObservedObject var audio: AudioController
    let showWindow: () -> Void
    @State private var visible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "headphones").font(.system(size: 19, weight: .medium))
                    .foregroundStyle(audio.active ? Color.blue : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Cloud III Audio Lab").font(.system(size: 14, weight: .semibold))
                    Text(audio.selectedDevice?.title ?? "未连接耳机")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if audio.preparing { ProgressView().controlSize(.small) }
                Toggle("音效", isOn: Binding(get: { audio.active || audio.preparing }, set: { enabled in
                    if enabled != (audio.active || audio.preparing) { audio.toggleEffects() }
                })).labelsHidden().toggleStyle(.switch).disabled(!audio.canToggle)
            }
            if audio.active {
                LiveSpectrum(audio: audio, visible: visible).frame(height: 22)
            }
            Picker("音效模式", selection: $audio.preset) {
                ForEach(["日常聆听", "空间体验"], id: \.self) { family in
                    Section(family) {
                        ForEach(EffectPreset.allCases.filter { $0.family == family }) { effect in
                            Label(effect.shortTitle, systemImage: effect.symbol).tag(effect)
                                .disabled(effect == .dts && (!audio.runtimeReady || audio.selectedDevice?.isPrimary == false))
                        }
                    }
                }
            }.labelsHidden().frame(maxWidth: .infinity)
            if audio.preset == .equalizer {
                Picker("均衡器对比", selection: $audio.comparingOriginal) {
                    Text("原声").tag(true)
                    Text("调音").tag(false)
                }.pickerStyle(.segmented).labelsHidden()
            }
            HStack(spacing: 9) {
                Image(systemName: audio.gain > 0 ? "speaker.wave.2" : "speaker.slash").foregroundStyle(.secondary)
                Slider(value: $audio.gain, in: 0...1).labelsHidden().accessibilityLabel("输出音量")
                Text("\(Int((audio.gain*100).rounded()))%").font(.caption).monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
            if audio.selectedDevice != nil && (audio.preparing || (!audio.active && !audio.canToggle) ||
                    (!audio.active && audio.status != "准备就绪，选择音效后开启" && audio.status != "音效已关闭，恢复原声") ||
                    audio.status.contains("未完成")) {
                Text(!audio.canToggle && audio.preset == .dts ? "请在主窗口中准备 DTS 或选择支持的耳机。" : audio.status).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            Divider()
            HStack {
                Button("打开主窗口", action: showWindow)
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }.buttonStyle(.plain).font(.system(size: 12))
        }.padding(17).frame(width: 292).fixedSize(horizontal: false, vertical: true)
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }
}
