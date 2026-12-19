import Foundation

enum EffectPreset: Int, CaseIterable, Identifiable, Codable {
    case natural, music, bass, subBass, voice, cinema, wide, surround, orbit, dts, equalizer
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .equalizer: return "自定义均衡器"
        case .natural: return "自然原声"
        case .music: return "温暖音乐"
        case .bass: return "低音增强"
        case .subBass: return "超重低音"
        case .voice: return "人声清晰"
        case .cinema: return "影院声场"
        case .wide: return "宽立体声"
        case .surround: return "环绕定位 · 虚拟音箱"
        case .orbit: return "360° 旋转声源"
        case .dts: return "官方 DTS 空间"
        }
    }
    var detail: String {
        switch self {
        case .equalizer: return "调节十个频段，保存自己的听感。"
        case .natural: return "保持原始左右声道，不加房间效果。"
        case .music: return "轻微增加低频温度，柔化高频。"
        case .bass: return "增强低频，自动匹配整体响度。"
        case .subBass: return "更强的低频重量；从较低音量开始试听。"
        case .voice: return "减少低频遮盖，突出人声区域。"
        case .cinema: return "低频、明亮度、立体声扩展和少量混响。"
        case .wide: return "扩大左右声场；双声道扩展效果。"
        case .surround: return "耳机虚拟声源，可选择方向；输入合为单声源，无头部追踪。"
        case .orbit: return "单一虚拟声源绕头旋转；双声道模拟，不是游戏原生 7.1。"
        case .dts: return "原版 DTS 房间虚拟化，需要首次准备官方运行环境。"
        }
    }
    var binaural: Bool { self == .surround || self == .orbit }
    var toneControl: Bool { [.music,.bass,.subBass,.voice,.cinema,.wide].contains(self) }
}
