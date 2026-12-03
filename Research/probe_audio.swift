// Read-only Core Audio device inventory. Does not open streams or change routing.
import CoreAudio
import Foundation

func address(_ selector: AudioObjectPropertySelector,
             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func name(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var property = address(selector)
    var size = UInt32(MemoryLayout<CFString?>.size)
    var value: CFString?
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0)
    }
    return status == noErr ? value as String? : nil
}

func channels(_ id: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
    var property = address(kAudioDevicePropertyStreamConfiguration, scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == noErr,
          size >= MemoryLayout<AudioBufferList>.size else { return 0 }
    let pointer = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { pointer.deallocate() }
    guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, pointer) == noErr else { return 0 }
    let list = UnsafeMutableAudioBufferListPointer(pointer.assumingMemoryBound(to: AudioBufferList.self))
    return list.reduce(0) { $0 + Int($1.mNumberChannels) }
}

var property = address(kAudioHardwarePropertyDevices)
var size: UInt32 = 0
let system = AudioObjectID(kAudioObjectSystemObject)
guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr else {
    fatalError("Cannot read Core Audio devices")
}
var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
let status = ids.withUnsafeMutableBytes {
    AudioObjectGetPropertyData(system, &property, 0, nil, &size, $0.baseAddress!)
}
guard status == noErr else { fatalError("Device inventory failed: \(status)") }
var devices: [[String: Any]] = []
for id in ids {
    let label = name(id, kAudioObjectPropertyName) ?? "Unknown"
    guard label.localizedCaseInsensitiveContains("HyperX") else { continue }
    var rateProperty = address(kAudioDevicePropertyNominalSampleRate)
    var rate: Float64 = 0
    var rateSize = UInt32(MemoryLayout<Float64>.size)
    let rateStatus = AudioObjectGetPropertyData(id, &rateProperty, 0, nil, &rateSize, &rate)
    var item: [String: Any] = [
        "name": label, "id": id,
        "outputChannels": channels(id, kAudioDevicePropertyScopeOutput),
        "inputChannels": channels(id, kAudioDevicePropertyScopeInput)
    ]
    if let uid = name(id, kAudioDevicePropertyDeviceUID) { item["uid"] = uid }
    if rateStatus == noErr { item["nominalSampleRate"] = rate }
    devices.append(item)
}
let json = try JSONSerialization.data(withJSONObject: ["devices": devices], options: [.prettyPrinted, .sortedKeys])
print(String(decoding: json, as: UTF8.self))
