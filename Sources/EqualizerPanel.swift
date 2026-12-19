import SwiftUI

@MainActor struct EqualizerPanel: View {
    @ObservedObject var audio: AudioController
    @State private var name = ""
    @State private var saving = false
    @State private var deleting = false
    @State private var highlighted: Int?
    private let labels = ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var editing: Bool { !audio.comparingOriginal }
    private var profile: TuningLibrary { audio.tuning }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("自定义均衡器").font(.system(size: 25, weight: .semibold))
                    Text(editing ? "拖动滑块调音，双击单个滑块归零。" : "已选择原声，切回调音即可继续编辑。")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("试听对比", selection: $audio.comparingOriginal) {
                    Text("原声").tag(true)
                    Text("调音").tag(false)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                    .help("开启音效后，无需暂停播放即可切换原声与当前调音")
            }
            Surface {
                VStack(spacing: 14) {
                    toolbar
                    EQResponse(gains: profile.gains, bypass: !editing, highlighted: highlighted)
                        .frame(minHeight: 80, maxHeight: 158)
                    HStack(spacing: 0) {
                        ForEach(0..<10, id: \.self) { i in
                            EQBand(label: labels[i], db: profile.gains[i], highlighted: $highlighted, index: i) { db in
                                if db != profile.gains[i] { audio.tuning.adjust(i, db) }
                            }
                        }
                    }
                    .disabled(!editing).opacity(editing ? 1 : 0.72)
                    .frame(minHeight: 158, maxHeight: 248)
                }
            }
            HStack(spacing: 12) {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                Text("输出音量").fontWeight(.medium)
                Slider(value: $audio.gain, in: 0...1).labelsHidden().accessibilityLabel("输出音量")
                    .frame(maxWidth: 210)
                Text("\(Int((audio.gain*100).rounded()))%").monospacedDigit().frame(width: 46, alignment: .trailing)
                Spacer()
                if audio.active {
                    LiveSpectrum(audio: audio, visible: audio.windowVisible)
                        .frame(maxWidth: 176).frame(height: 20)
                    Spacer()
                }
                Label(editing ? "自动响度" : "原声增益", systemImage: "waveform.path")
                Label("峰值保护", systemImage: "checkmark.shield")
            }.font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
        .padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 24)
        .frame(maxWidth: 1150, maxHeight: .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $saving) {
            VStack(alignment: .leading, spacing: 14) {
                Text("保存调音方案").font(.headline)
                TextField("方案名称", text: $name).textFieldStyle(.roundedBorder)
                Text(trimmed.isEmpty || profile.available(trimmed) ? "方案保存在这台 Mac 上。" :
                        (trimmed.count > 28 ? "名称最多 28 个字符。" : "名称已存在，请换一个名称。"))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("取消") { saving = false }.keyboardShortcut(.cancelAction)
                    Button("保存") { audio.tuning.saveAs(trimmed); saving = false }
                        .disabled(!profile.available(trimmed)).keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 360)
        }
        .alert("删除“\(profile.selected)”？", isPresented: $deleting) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { audio.tuning.deleteSelected() }
        } message: { Text("删除已保存的方案，保留当前调音数值。") }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Picker("调音方案", selection: Binding(get: { profile.selected }, set: { audio.tuning.select($0) })) {
                Section("内置") { ForEach(TuningLibrary.defaults) { Text($0.name).tag($0.name) } }
                if !profile.saved.isEmpty {
                    Section("我的方案") { ForEach(profile.saved) { Text($0.name).tag($0.name) } }
                }
            }.labelsHidden().frame(minWidth: 130, maxWidth: 205, alignment: .leading)
            if profile.modified {
                Button("还原") { audio.tuning.select(profile.selected) }.buttonStyle(.link)
                    .help("撤销对当前方案的修改")
            }
            Spacer()
            Text("10 段  ·  ±9 dB").foregroundStyle(.secondary).monospacedDigit()
            Button(profile.isCustom ? "另存为…" : "保存方案…") { name = ""; saving = true }
            if profile.isCustom {
                Menu {
                    Button("更新当前方案") { audio.tuning.overwrite() }.disabled(!profile.modified)
                    Divider()
                    Button("删除方案…", role: .destructive) { deleting = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("管理方案")
            }
        }.font(.system(size: 12))
    }
}

private struct EQResponse: View {
    let gains: [Float]
    let bypass: Bool
    let highlighted: Int?
    var body: some View {
        Canvas { context, size in
            let w = size.width, mid = size.height/2
            let color = Color.blue
            var points = [Float](repeating: 0, count: 241)
            let count = points.count
            HSFXEQCurve(gains, &points, count)
            let range = CGFloat(max(10, points.map(abs).max() ?? 0)) + 1
            for index in 0..<10 {
                let x = w * (CGFloat(index) + 0.5) / 10
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: 0))
                tick.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(tick, with: .color(.primary.opacity(highlighted == index ? 0.20 : 0.06)), lineWidth: 1)
            }
            var zero = Path()
            zero.move(to: CGPoint(x: 0, y: mid))
            zero.addLine(to: CGPoint(x: w, y: mid))
            context.stroke(zero, with: .color(bypass ? color : .secondary.opacity(0.4)), style: StrokeStyle(lineWidth: bypass ? 2 : 1, dash: bypass ? [] : [3, 4]))
            var line = Path()
            for (i, value) in points.enumerated() {
                let point = CGPoint(x: w*CGFloat(i)/CGFloat(count-1), y: mid - mid*CGFloat(value)/range)
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            if !bypass {
                var area = line
                area.addLine(to: CGPoint(x: w, y: mid))
                area.addLine(to: CGPoint(x: 0, y: mid))
                area.closeSubpath()
                context.fill(area, with: .color(color.opacity(0.12)))
            }
            context.stroke(line, with: .color(bypass ? .secondary.opacity(0.4) : color), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }.accessibilityHidden(true).help("均衡器频率响应，虚线表示 0 dB。曲线不含整体响度补偿。")
    }
}

private struct EQBand: View {
    let label: String
    let db: Float
    @Binding var highlighted: Int?
    let index: Int
    let change: (Float) -> Void
    @State private var start: Float?
    @FocusState private var focused: Bool
    private var reading: String { db == 0 ? "0" : String(format: "%+.1f", db) }
    private func update(_ value: Float) { change(max(-9, min(9, (value * 2).rounded()/2))) }
    var body: some View {
        VStack(spacing: 9) {
            Text(reading).monospacedDigit().foregroundStyle(db == 0 ? Color.secondary : Color.blue)
            GeometryReader { geo in
                let height = max(1, geo.size.height - 18)
                let offset = -CGFloat(db)/18 * height
                ZStack {
                    Capsule().fill(.primary.opacity(0.1)).frame(width: 4, height: height)
                    Capsule().fill(.blue).frame(width: 4, height: abs(offset)).offset(y: offset/2)
                    Capsule().fill(.secondary.opacity(0.4)).frame(width: 13, height: 1)
                    Circle().fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(Circle().strokeBorder(.blue, lineWidth: highlighted == index || focused ? 3 : 1.5))
                        .frame(width: 18, height: 18).shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                        .offset(y: offset)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { update(0) }
                .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
                    if start == nil { start = db }
                    update((start ?? db) - Float(drag.translation.height / height)*18)
                }.onEnded { _ in start = nil })
            }
            Text(label.hasSuffix("k") ? String(label.dropLast()) + " kHz" : label + " Hz").foregroundStyle(.secondary)
        }.font(.system(size: 12, weight: .medium))
        .onHover { if $0 { highlighted = index } else if highlighted == index { highlighted = nil } }
        .focusable().focused($focused)
        .onKeyPress(.upArrow) { update(db + 0.5); return .handled }
        .onKeyPress(.downArrow) { update(db - 0.5); return .handled }
        .accessibilityElement(children: .ignore).accessibilityLabel(label + " Hz").accessibilityValue(reading + " dB")
        .accessibilityAdjustableAction { direction in
            update(db + (direction == .increment ? 0.5 : -0.5))
        }
    }
}
