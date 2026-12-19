import AVFoundation
import AudioToolbox

final class LevelReference {
    let pointer: OpaquePointer
    init?() { guard let pointer = HSLevelCreate() else { return nil }; self.pointer = pointer }
    deinit { HSLevelDestroy(pointer) }
}

// The same final stage protects EQ, reverb, HRTF and DTS. Faders are after
// matching/limiting, so level matching cannot undo a zero-gain warmup or fade.
final class OutputProtection {
    let spectrum = SpectrumAnalyzer()
    let meter: LevelReference
    let bus = AVAudioMixerNode()
    let compensation = AVAudioUnitEQ(numberOfBands: 0)
    let limiter: AVAudioUnitEffect
    let engine: AVAudioEngine
    static let ceilingGain: Float = 0.89125094 // -1 dBFS peak ceiling
    private var timer: Timer?
    private var tapped = false
    private let matchingEnabled: Bool

    init(engine: AVAudioEngine, meter: LevelReference, matchingEnabled: Bool = true) throws {
        self.engine = engine; self.meter = meter; self.matchingEnabled = matchingEnabled
        limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        let stereo = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        for node in [bus as AVAudioNode, compensation, limiter] { engine.attach(node) }
        engine.connect(bus, to: compensation, format: stereo)
        engine.connect(compensation, to: limiter, format: stereo)
        engine.connect(limiter, to: engine.mainMixerNode, format: stereo)
        for (parameter, value) in [(kLimiterParam_PreGain, Float(1)), (kLimiterParam_AttackTime, 0.003), (kLimiterParam_DecayTime, 0.05)] {
            let result = AudioUnitSetParameter(limiter.audioUnit, parameter, kAudioUnitScope_Global, 0, value, 0)
            if result != noErr { throw NSError(domain: "CloudIIIOutput", code: Int(result), userInfo: [NSLocalizedDescriptionKey: "无法准备峰值保护"]) }
        }
        setGain(1)
    }
    func startMatching() {
        let meter = self.meter, spectrum = self.spectrum
        bus.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { return }
            let right = channels[buffer.format.channelCount > 1 ? 1 : 0]
            HSLevelProcessed(meter.pointer, channels[0], right, Int(buffer.frameLength))
            spectrum?.push(channels[0], right, Int(buffer.frameLength))
        }
        tapped = true
        timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in self?.updateMatching() }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }
    func updateMatching() { compensation.globalGain = matchingEnabled ? HSLevelGainDB(meter.pointer) : 0 }
    func setGain(_ gain: Float) { engine.mainMixerNode.outputVolume = max(0, min(1, gain)) * Self.ceilingGain }
    func stop() {
        timer?.invalidate(); timer = nil
        if tapped { bus.removeTap(onBus: 0); tapped = false }
    }
    deinit { stop() }
}
