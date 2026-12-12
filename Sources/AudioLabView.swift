import SwiftUI

private extension EffectPreset {
    var symbol: String {
        switch self {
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
    var family: String { rawValue < 5 ? "日常聆听" : "空间体验" }
}

private struct Surface<Content: View>: View {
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
    @State private var connectionNotice: HeadphoneDevice?
    @State private var connectionNoticeTask: Task<Void, Never>?

    init(audio: AudioController? = nil) { _audio = StateObject(wrappedValue: audio ?? AudioController()) }
    private var connected: Bool { audio.selectedDevice != nil }
    private var selectedDevice: HeadphoneDevice? { audio.selectedDevice }
    private var canToggle: Bool {
        audio.active || audio.preparing || (connected && !audio.setupBusy &&
            (audio.preset != .dts || (audio.runtimeReady && selectedDevice?.isPrimary == true)))
    }
    private var selection: Binding<EffectPreset?> {
        Binding(get: { audio.preset }, set: { if let value = $0 { audio.preset = value } })
    }
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 214)
            VStack(spacing: 0) {
                #if UI_PREVIEW
                mainContent.frame(maxHeight: .infinity, alignment: .top)
                #else
                ScrollView { mainContent }
                #endif
                powerBar
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .tint(.blue)
        .frame(minWidth: 860, idealWidth: 940, minHeight: 650, idealHeight: 700)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.container, edges: .top)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in audio.refresh() }
        .overlay(alignment: .bottomTrailing) {
            if let device = connectionNotice {
                connectionBanner(device)
                    .padding(.trailing, 30)
                    .padding(.bottom, 86)
                    .transition(reduceMotion ? .opacity : .offset(x: 44).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: audio.devices) { previous, current in
            let existing = Set(previous.map(\.uid))
            if let device = current.first(where: { !existing.contains($0.uid) }) {
                announceConnection(device)
            } else if let notice = connectionNotice, !current.contains(where: { $0.uid == notice.uid }) {
                dismissConnection()
            }
        }
        .onDisappear {
            connectionNoticeTask?.cancel()
            connectionNotice = nil
            audio.stop()
            audio.stopDemo()
        }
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
        }    }

    private func announceConnection(_ device: HeadphoneDevice) {
        connectionNoticeTask?.cancel()
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.92)) {
            connectionNotice = device
        }
        connectionNoticeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            dismissConnection()
        }
    }

    private func dismissConnection() {
        connectionNoticeTask?.cancel()
        connectionNoticeTask = nil
        withAnimation(.easeOut(duration: 0.18)) { connectionNotice = nil }
    }

    private func connectionBanner(_ device: HeadphoneDevice) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "headphones")
                .font(.title3.weight(.medium)).foregroundStyle(.blue)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("耳机已连接").font(.system(size: 12, weight: .semibold))
                Text(device.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 10)
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .windowBackgroundColor))
            } else {
                RoundedRectangle(cornerRadius: 14).fill(.regularMaterial)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.1)))
        .accessibilityElement(children: .combine)
    }

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            heading
            hero
            volume
            parameters
                .transition(.opacity)
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: audio.preset)
        }.padding(.horizontal, 30).padding(.top, 38).padding(.bottom, 24)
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
                effectSection("日常聆听", presets: Array(EffectPreset.allCases.prefix(5)))
                effectSection("空间体验", presets: Array(EffectPreset.allCases.suffix(5)))
            }
            .listStyle(.sidebar).scrollContentBackground(.hidden)
            .accessibilityLabel("选择音效，可在播放中直接切换")
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 9) {
                    Image(systemName: connected ? "headphones" : "cable.connector").font(.system(size: 16))
                        .foregroundStyle(connected ? Color.primary : Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(selectedDevice?.title ?? "等待连接耳机").lineLimit(1).font(.system(size: 12, weight: .medium))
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

            Picker("选择输出", selection: $audio.selected) {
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
        HStack(alignment: .top, spacing: 19) {
            Group {
                if audio.preset == .subBass {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !audio.active || reduceMotion)) { context in
                        BassHeadphones(
                            level: reduceMotion ? 0 : audio.bassVisualLevel,
                            time: context.date.timeIntervalSinceReferenceDate
                        )
                    }
                } else {
                    Image(systemName: audio.preset.symbol).font(.system(size: 29, weight: .light))
                }
            }
            .foregroundStyle(.blue).frame(width: 70, height: 70)
            .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 21))
            .clipShape(RoundedRectangle(cornerRadius: 21))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 9) {
                Text(audio.preset.family).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Text(audio.preset.title).font(.system(size: 27, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text(audio.preset.detail).font(.system(size: 13)).foregroundStyle(.secondary).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
    private var powerBar: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(connected ? audio.status : "连接飓风三，或在“输出设备”中选择其他耳机")
                    .font(.system(size: 12, weight: .medium)).lineLimit(2).help(audio.status)
                Text(audio.active ? audio.detail : "48 kHz · 双声道 · 本机处理")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if audio.active || audio.preparing { audio.stop() } else { audio.start() }
            } label: {
                Label(audio.active ? "关闭音效" : (audio.preparing ? "取消准备" : "开启音效"), systemImage: "power")
                    .font(.system(size: 13, weight: .semibold)).frame(minWidth: 96).padding(.vertical, 3)
            }.buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!canToggle).keyboardShortcut(.return, modifiers: .command)
                .help("开启或关闭音效（⌘↩）")
        }.padding(.horizontal, 30).padding(.vertical, 22)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.7))
    }
    private var helpContent: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Cloud III Audio Lab").font(.headline)
            Text("播放中可直接选择音效。系统会先准备新模式，再平滑切换；音量匹配和峰值保护会继续工作。")
            Text("飓风三支持 Mac 的 3.5 mm 接口与随附 USB 声卡。在“输出设备”中开启“显示其他耳机”后，可手动选择 USB 或蓝牙立体声输出使用原生音效。")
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

private struct BassHeadphones: View {
    let level: Double
    let time: TimeInterval

    var body: some View {
        ZStack {
            ForEach(0..<2) { index in
                let diameter = 38 + Double(index) * 9 + level * 13
                Circle()
                    .strokeBorder(Color.blue.opacity(level * (index == 0 ? 0.44 : 0.24)), lineWidth: 1.2)
                    .frame(width: diameter, height: diameter)
            }
            Image(systemName: "headphones")
                .font(.system(size: 29, weight: .medium))
                .scaleEffect(1 + level * 0.085)
                .offset(x: sin(time * 2 * .pi * 7) * 1.8 * level)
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
