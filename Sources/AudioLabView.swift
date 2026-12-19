import SwiftUI

extension EffectPreset {
    var symbol: String {
        switch self {
        case .equalizer: return "slider.vertical.3"
        case .natural: return "waveform"
        case .music: return "music.note"
        case .bass: return "speaker.wave.2"
        case .subBass: return "speaker.wave.3"
        case .voice: return "person.wave.2"
        case .cinema: return "film"
        case .wide: return "arrow.left.and.right"
        case .surround: return "dot.radiowaves.left.and.right"
        case .orbit: return "rotate.3d"
        case .dts: return "sparkles"
        }
    }
    var shortTitle: String {
        switch self {
        case .surround: return "虚拟音箱"
        case .orbit: return "360° 旋转"
        case .dts: return "DTS 空间"
        default: return title
        }
    }
    var family: String { rawValue < 5 || self == .equalizer ? "日常聆听" : "空间体验" }
}

struct Surface<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.primary.opacity(contrast == .increased ? 0.28 : 0.06)))
    }
}

@MainActor struct ContentView: View {
    @StateObject private var audio: AudioController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var showingHelp = false
    @State private var showingOutputs = false
    @State private var addingJack = false
    @State private var jackTitle = ""

    init(audio: AudioController? = nil) { _audio = StateObject(wrappedValue: audio ?? AudioController()) }
    private var connected: Bool { audio.selectedDevice != nil }
    private var selectedDevice: HeadphoneDevice? { audio.selectedDevice }
    private var selection: Binding<EffectPreset?> {
        Binding(get: { audio.preset }, set: { if let value = $0 { audio.preset = value } })
    }
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 214)
            VStack(spacing: 0) {
                if audio.preset == .equalizer {
                    EqualizerPanel(audio: audio)
                        .id(audio.selectedDevice?.uid)
                } else {
                    HStack(spacing: 0) {
                        #if UI_PREVIEW
                        mainContent.frame(maxHeight: .infinity, alignment: .top)
                        #else
                        ScrollView { mainContent }.scrollBounceBehavior(.basedOnSize).frame(width: 410)
                        #endif
                        HeadphoneShowcase(audio: audio)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .layoutPriority(1)
                    }
                }
                powerBar
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .tint(.blue)
        .frame(minWidth: 1060, idealWidth: 1180, minHeight: 650, idealHeight: 740)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.container, edges: .top)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in audio.refresh() }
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

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            heading
            hero
            volume
            parameters
                .transition(.opacity)
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: audio.preset)
        }.padding(.leading, 28).padding(.trailing, 16).padding(.top, 38).padding(.bottom, 24)
            .frame(width: 410)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: "headphones").font(.system(size: 23, weight: .medium))
                    .foregroundStyle(.blue).frame(width: 40, height: 40)
                    .background(.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text("CLOUD III").font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
                    Text("Audio Lab").font(.system(size: 19, weight: .semibold))
                }
            }.padding(.horizontal, 20).padding(.top, 44).padding(.bottom, 22)
            List(selection: selection) {
                effectSection("日常聆听", presets: [.natural, .music, .bass, .subBass, .voice, .equalizer])
                effectSection("空间体验", presets: [.cinema, .wide, .surround, .orbit, .dts])
            }
            .listStyle(.sidebar).scrollContentBackground(.hidden)
            .accessibilityLabel("选择音效，可在播放中直接切换")
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 9) {
                    Image(systemName: connected ? "headphones" : "cable.connector").font(.system(size: 16))
                        .foregroundStyle(connected ? Color.primary : Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(audio.outputTitle ?? "等待连接耳机").lineLimit(1).font(.system(size: 12, weight: .medium))
                        Text(selectedDevice?.connectionLabel ?? "飓风三 · 3.5 mm 或 USB").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button { audio.refresh() } label: { Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium)) }
                        .buttonStyle(.borderless).disabled(audio.active || audio.preparing)
                        .help("重新检测耳机").accessibilityLabel("重新检测耳机")
                }
                Button {
                    audio.refresh()
                    showingOutputs.toggle()
                } label: {
                    Label("输出设备", systemImage: "slider.horizontal.3")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showingOutputs, arrowEdge: .trailing) { outputOptions }
                Button { showingHelp.toggle() } label: {
                    Label("使用说明", systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(.secondary)
                }.buttonStyle(.plain)
                    .popover(isPresented: $showingHelp, arrowEdge: .trailing) { helpContent }
            }.padding(20)
        }
        .background {
            if reduceTransparency { Color(nsColor: .controlBackgroundColor) }
            else { Rectangle().fill(.regularMaterial) }
        }
    }
    private var outputOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("输出设备").font(.headline)
            Toggle("显示其他耳机", isOn: $audio.showOtherOutputs)
                .disabled(audio.active || audio.preparing)

            Picker("选择输出", selection: Binding(get: { audio.selected }, set: { audio.selectOutput($0) })) {
                if !connected { Text("请选择设备").tag(AudioObjectID(0)) }
                let primary = audio.availableOutputs.filter(\.isPrimary)
                let other = audio.availableOutputs.filter { !$0.isPrimary }
                if !primary.isEmpty {
                    Section("飓风三与 3.5 mm 接口") {
                        ForEach(primary) { device in Text(device.title).tag(device.id) }
                    }
                }
                if !other.isEmpty {
                    Section("其他 USB / 蓝牙音频") {
                        ForEach(other) { device in Text(device.title).tag(device.id) }
                    }
                }
            }
            .disabled(audio.active || audio.preparing || audio.availableOutputs.isEmpty)

            if selectedDevice?.connection == .analog {
                jackSelector
            } else if connected {
                Label("自动记住这副耳机的音效和均衡器", systemImage: "checkmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if audio.active || audio.preparing {
                Text("关闭音效后可切换输出设备。")
                    .font(.caption).foregroundStyle(.secondary)
            } else if audio.showOtherOutputs && !audio.availableOutputs.contains(where: { !$0.isPrimary }) {
                Text("未检测到其他设备。请先连接 USB 耳机，或在系统设置中连接蓝牙耳机。")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 300)
    }

    private var jackSelector: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Picker("耳机档案", selection: Binding(get: { audio.jack.selected }, set: { audio.selectJack($0) })) {
                    ForEach(audio.jack.names.indices, id: \.self) { index in
                        Text(audio.jack.names[index]).tag(index)
                    }
                }
                Button {
                    jackTitle = ""
                    addingJack.toggle()
                } label: { Image(systemName: addingJack ? "xmark" : "plus") }
                    .accessibilityLabel(addingJack ? "取消" : "新建耳机档案")
                    .help("为同一插孔的另一副耳机新建档案")
            }
            if addingJack {
                let name = jackTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                HStack {
                    TextField("输入耳机名称", text: $jackTitle).textFieldStyle(.roundedBorder)
                    Button("新建") {
                        audio.addJack(name)
                        addingJack = false
                    }.disabled(!audio.jack.accepts(name))
                }
                if !name.isEmpty && !audio.jack.accepts(name) {
                    Text(name.count > 24 ? "名称最多 24 个字符" : "此名称已使用").font(.caption)
                }
            }
            Text("3.5 mm 插孔无法识别耳机型号。换耳机后选择对应档案，即可恢复上次调音。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .disabled(audio.active || audio.preparing)
        .onDisappear { addingJack = false; jackTitle = "" }
    }

    private func effectSection(_ title: String, presets: [EffectPreset]) -> some View {
        Section {
            ForEach(presets) { preset in
                HStack(spacing: 11) {
                    Image(systemName: preset.symbol).font(.system(size: 14)).frame(width: 20)
                    Text(preset.shortTitle).font(.system(size: 13, weight: audio.preset == preset ? .semibold : .regular))
                    Spacer(minLength: 0)
                    if preset == .dts && !audio.runtimeReady {
                        Image(systemName: "arrow.down.circle").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 5).tag(preset)
                    .accessibilityLabel(preset.title + (preset == .dts && !audio.runtimeReady ? "，需要首次准备" : ""))
            }
        } header: { Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.top, 8) }
    }
    private var heading: some View {
        HStack {
            Text("声音控制").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 6) {
                if audio.preparing { ProgressView().controlSize(.mini) }
                else { Circle().fill(audio.active ? Color.green : Color.secondary.opacity(0.5)).frame(width: 6, height: 6) }
                Text(!connected ? "未连接耳机" : (audio.preparing ? (audio.active ? "正在切换" : "正在准备") : (audio.active ? "音效已开启" : "音效已关闭")))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }.padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.primary.opacity(0.04), in: Capsule())
        }
    }
    private var hero: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(audio.preset.family).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            Text(audio.preset.title).font(.system(size: 25, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Text(audio.preset.detail).font(.system(size: 13)).foregroundStyle(.secondary).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 114, alignment: .leading)
    }
    private var volume: some View {
        Surface {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("输出音量").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("\(Int(audio.gain * 100))").font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
                    Text("%").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).padding(.leading, -5)
                }
                HStack(spacing: 12) {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(value: $audio.gain, in: 0...1).labelsHidden().accessibilityLabel("输出音量")
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }.font(.system(size: 12))
                HStack(spacing: 14) {
                    Label(audio.preset == .natural ? "原声增益" : "自动响度", systemImage: "waveform.path")
                    Label("峰值保护", systemImage: "checkmark.shield")
                }.font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }
    @ViewBuilder private var parameters: some View {
        if audio.preset.toneControl {
            Surface {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        Text("效果强度").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text("\(Int(audio.amount * 100))%").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: $audio.amount, in: 0...1).labelsHidden().accessibilityLabel("效果强度")
                    HStack {
                        Text("轻柔"); Spacer(); Text("鲜明")
                    }.font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        } else if audio.preset.binaural {
            Surface {
                HStack(spacing: 24) {
                    if audio.preset == .surround {
                        SourceCompass(angle: $audio.angle, interactive: true)
                    } else {
                        TimelineView(.animation(minimumInterval: 0.05, paused: !audio.active || audio.preparing || reduceMotion)) { _ in
                            SourceCompass(angle: .constant((reduceMotion || audio.preparing) ? 0 : Float(audio.visualSourceAngle)), interactive: false)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text(audio.preset == .surround ? "声源方向" : "绕头旋转").font(.system(size: 13, weight: .semibold))
                        if audio.preset == .surround {
                            Text("\(Int(audio.angle))°").font(.system(size: 23, weight: .medium, design: .rounded)).monospacedDigit()
                            Slider(value: $audio.angle, in: -180...180).labelsHidden().accessibilityLabel("声源方向")
                            Button("回到正前方") { audio.angle = 0 }.buttonStyle(.link).font(.system(size: 11))
                        } else {
                            Text("声音约每 20 秒环绕一周。").font(.system(size: 12)).foregroundStyle(.secondary)
                            Text("戴上耳机体验前后与左右的变化。").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else if audio.preset == .dts && selectedDevice?.isPrimary == false {
            Surface {
                Label("使用飓风三体验 DTS 空间。当前设备可选用原生音效。", systemImage: "headphones")
                    .font(.system(size: 13))
            }
        } else if audio.preset == .dts {
            Surface {
                VStack(alignment: .leading, spacing: 12) {
                    Label(audio.runtimeReady ? "DTS 已准备好" : "首次使用 DTS", systemImage: audio.runtimeReady ? "checkmark.circle" : "arrow.down.circle")
                        .font(.system(size: 13, weight: .semibold))
                    if audio.runtimeReady {
                        Text("可直接开启，或在播放中切换到此模式。").font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        Text("导入官方 NGENUITY Legacy 2.39.0.0 安装器。首次准备需下载约 226 MB，其他原生音效可直接使用。")
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(3)
                        HStack {
                            Button(audio.setupBusy ? "正在准备…" : "导入安装器") { audio.setupRuntime() }.disabled(audio.setupBusy)
                            if audio.setupBusy { ProgressView().controlSize(.small) }
                            Spacer()
                            Link("下载官方版本 ↗", destination: URL(string: "https://files.hyperx.com/software-installers/Ngenuity_Installer/HyperX_NGENUITY_Installer_2.39.0.0.exe")!)
                                .font(.system(size: 11))
                        }
                    }
                }
            }
        } else {
            Surface {
                HStack(alignment: .top, spacing: 13) {
                    Image(systemName: "ear").font(.system(size: 20, weight: .light)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("让声音保持本来的样子").font(.system(size: 13, weight: .semibold))
                        Text("不添加房间效果。想换一种听感，直接选择左侧音效即可。")
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(3)
                    }
                }
            }
        }
    }
    private var playbackStatus: String {
        guard connected else { return "连接飓风三，或在“输出设备”中选择其他耳机" }
        if audio.active && !audio.preparing && audio.preset == .equalizer && audio.status == audio.preset.title + "已开启" {
            return audio.comparingOriginal ? "正在对比原声" : "正在使用均衡器"
        }
        return audio.status
    }
    private var powerBar: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(playbackStatus)
                    .font(.system(size: 12, weight: .medium)).lineLimit(2).help(audio.status)
                Text(audio.active ? audio.detail : "48 kHz · 双声道 · 本机处理")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button {
                audio.toggleEffects()
            } label: {
                Label(audio.active ? "关闭音效" : (audio.preparing ? "取消准备" : "开启音效"), systemImage: "power")
                    .font(.system(size: 13, weight: .semibold)).frame(minWidth: 96).padding(.vertical, 3)
            }.buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!audio.canToggle).keyboardShortcut(.return, modifiers: .command)
                .help("开启或关闭音效（⌘↩）")
        }.padding(.horizontal, 30).padding(.vertical, 22)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.7))
    }
    private var helpContent: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Cloud III Audio Lab").font(.headline)
            Text("关闭窗口后音效继续运行。点菜单栏的耳机图标可以开关音效、切换模式、调节音量或退出。")
            Text("播放中可直接选择音效。系统会先准备新模式，再平滑切换；音量匹配和峰值保护会继续工作。")
            Text("飓风三支持 Mac 的 3.5 mm 接口与随附 USB 声卡。在“输出设备”中开启“显示其他耳机”后，可手动选择 USB 或蓝牙立体声输出使用原生音效。")
            Text("在自定义均衡器中，拖动调节、双击归零。选择原声可以暂时旁通均衡器。切换方案前，请先保存想保留的修改。")
            Label("音频仅在本机处理，不保存或上传。", systemImage: "lock.shield")
            if !RuntimeSetup.isStandalone {
                HStack {
                    Button("空间关闭试听") { audio.demo(false) }
                    Button("DTS 试听") { audio.demo(true) }
                    Button("停止") { audio.stopDemo() }
                }
            }
            Link("项目与使用说明 ↗", destination: URL(string: "https://github.com/3356292011k-blip/cloud-iii-audio-lab")!)
        }.font(.system(size: 12)).lineSpacing(3).padding(24).frame(width: 340)
    }
}

/// A persistent 3D product stage with a separate, optional bass-wave timeline.
private struct HeadphoneShowcase: View {
    @ObservedObject var audio: AudioController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var applicationActive = NSApp.isActive
    @State private var revealed = false
    @State private var entranceTask: Task<Void, Never>?
    @State private var entranceID = 0
    private var animatingBass: Bool {
        audio.active && !audio.preparing && audio.preset == .subBass && !reduceMotion && applicationActive
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 28)
            GeometryReader { geometry in
                ZStack {
                    Ellipse().fill(Color.primary.opacity(0.07))
                        .frame(width: geometry.size.width * 0.62, height: 20)
                        .blur(radius: 17).offset(y: geometry.size.height * 0.42)
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animatingBass)) { context in
                        let level = animatingBass ? audio.bassVisualLevel : 0
                        let time = context.date.timeIntervalSinceReferenceDate
                        ZStack {
                            ForEach(0..<3) { index in
                                let phase = (time * 0.8 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                                Ellipse().stroke(Color.red.opacity(level * (1 - phase) * 0.32), lineWidth: 1.5)
                                    .frame(width: geometry.size.width * 0.76, height: geometry.size.width * 0.9)
                                    .scaleEffect(0.72 + phase * 0.65).offset(y: 35)
                            }
                        }
                    }.allowsHitTesting(false).accessibilityHidden(true)
                    HeadphoneModelView(entranceID: entranceID, reduceMotion: reduceMotion)
                }.frame(width: geometry.size.width, height: geometry.size.height)
            }
            .frame(maxHeight: 540)
            if audio.active && !reduceMotion {
                LiveSpectrum(audio: audio, visible: audio.windowVisible)
                    .frame(width: 220, height: 26).padding(.top, 4)
            }

            VStack(spacing: 8) {
                Text("HYPERX").font(.system(size: 10, weight: .semibold)).tracking(3).foregroundStyle(.secondary)
                Text("Cloud III").font(.system(size: 29, weight: .medium))
                HStack(spacing: 6) {
                    Circle().fill(audio.selectedDevice == nil ? Color.secondary : Color.green).frame(width: 5, height: 5)
                    Text(audio.outputTitle ?? "等待连接耳机")
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .opacity(revealed ? 1 : 0)
            .padding(.top, audio.active && !reduceMotion ? 8 : 20)
            .padding(.bottom, audio.active && !reduceMotion ? 12 : 30)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onAppear { applicationActive = NSApp.isActive; enter() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in applicationActive = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in applicationActive = false }
        .onChange(of: audio.selectedDevice?.uid) { previous, current in
            if current != nil && current != previous { enter() }
        }
        .onDisappear { entranceTask?.cancel() }
    }

    private func enter() {
        entranceTask?.cancel()
        entranceID += 1
        guard !reduceMotion else { revealed = true; return }
        // Reset without an implicit transition, then reveal on a later frame.
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { revealed = false }
        entranceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 2.2)) { revealed = true }
        }
    }
}

private struct SourceCompass: View {
    @Binding var angle: Float
    let interactive: Bool
    @State private var grabOffset: Double?
    private let size: CGFloat = 126
    private func bearing(_ point: CGPoint) -> Double { atan2(Double(point.x - size / 2), -Double(point.y - size / 2)) * 180 / .pi }
    private func normalized(_ degrees: Double) -> Float { Float((degrees + 540).truncatingRemainder(dividingBy: 360) - 180) }
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1).padding(13)
            Circle().stroke(Color.primary.opacity(0.04), lineWidth: 1).padding(33)
            Image(systemName: "headphones").font(.system(size: 24, weight: .light)).foregroundStyle(.secondary)
            Text("前").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).offset(y: -size / 2 + 2)
            Text("后").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).offset(y: size / 2 - 2)
            Circle().fill(.blue).frame(width: 11, height: 11)
                .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 2))
                .shadow(color: .blue.opacity(0.15), radius: 4, y: 2)
                .offset(x: sin(CGFloat(angle) * .pi / 180) * 50, y: -cos(CGFloat(angle) * .pi / 180) * 50)
        }.frame(width: size, height: size).contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard interactive, hypot(value.startLocation.x - size / 2, value.startLocation.y - size / 2) > 20 else { return }
                if grabOffset == nil { grabOffset = Double(angle) - bearing(value.startLocation) }
                angle = normalized(bearing(value.location) + (grabOffset ?? 0))
            }.onEnded { _ in grabOffset = nil })
            .accessibilityElement(children: .ignore).accessibilityLabel(interactive ? "虚拟声源方向" : "旋转声源示意")
            .accessibilityValue(interactive ? "\(Int(angle))度" : "每20秒绕头一周")
            .accessibilityAdjustableAction { direction in
                guard interactive else { return }
                switch direction { case .increment: angle = normalized(Double(angle) + 15); case .decrement: angle = normalized(Double(angle) - 15); @unknown default: break }
            }
    }
}
