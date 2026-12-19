import Foundation
import AVFoundation

final class ToneFixture: @unchecked Sendable {
    // Accessed only by the serial offline rendering thread.
    var frame = 0
    let frequency: Double
    let amplitude: Float
    let eq = HSFXCreate(10)!
    deinit { HSFXDestroy(eq) }
    init(_ frequency: Double, _ amplitude: Float) { self.frequency = frequency; self.amplitude = amplitude }
    func render(_ frames: AVAudioFrameCount, _ buffers: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let list = UnsafeMutableAudioBufferListPointer(buffers)
        for i in 0..<Int(frames) {
            let sample = frequency < 0 ? ((frame + i) % 4096 == 0 ? amplitude : 0) : amplitude * Float(sin(2 * .pi * frequency * Double(frame + i) / 48000))
            for buffer in list { buffer.mData!.assumingMemoryBound(to: Float.self)[i] = sample }
        }
        if frequency == 500 {
            let gains = [Float](repeating: frame < 48000 ? 9 : -9, count: 10)
            HSFXSetEQ(eq, gains, frame > 96000 ? 1 : 0)
            HSFXProcess(eq, list[0].mData!.assumingMemoryBound(to: Float.self),
                        list[1].mData!.assumingMemoryBound(to: Float.self), Int(frames))
        }
        frame += Int(frames)
        return noErr
    }
}
@main enum ProtectionTest {
    static func main() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        for (frequency, amplitude) in [(1000.0, Float(0.1)), (1000.0, 0.7), (40.0, 0.7), (40.0, 3.2), (1000.0, 3.2), (-1.0, 8), (500.0, 0.8)] {
            let engine = AVAudioEngine(), meter = LevelReference()!
            let protection = try OutputProtection(engine: engine, meter: meter, matchingEnabled: false)
            // Deliberately mismatched meter input must never alter natural mode.
            let original = [Float](repeating: 0.1, count: 4096), quiet = [Float](repeating: 0.01, count: 4096)
            original.withUnsafeBufferPointer { a in quiet.withUnsafeBufferPointer { b in
                HSLevelReference(meter.pointer, a.baseAddress!, a.baseAddress!, 4096)
                HSLevelProcessed(meter.pointer, b.baseAddress!, b.baseAddress!, 4096)
            } }
            protection.compensation.globalGain = 6
            protection.updateMatching()
            precondition(protection.compensation.globalGain == 0)
            let fixture = ToneFixture(frequency, amplitude)
            let node = AVAudioSourceNode(format: format) { _, _, frames, buffers in fixture.render(frames, buffers) }
            engine.attach(node); engine.connect(node, to: protection.bus, format: format)
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
            try engine.start()
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
            var peak: Float = 0, energy = 0.0, sine = 0.0, cosine = 0.0, ss = 0.0, cc = 0.0, sc = 0.0, samples = 0
            for block in 0..<150 {
                let result = try engine.renderOffline(1024, to: buffer)
                precondition(result == .success)
                let data = buffer.floatChannelData![0]
                for i in 0..<Int(buffer.frameLength) {
                    let value = data[i]
                    precondition(value.isFinite)
                    peak = max(peak, abs(value))
                    if block >= 50 {
                        let phase = 2 * Double.pi * frequency * Double(block * 1024 + i) / 48000
                        energy += Double(value * value); sine += Double(value) * sin(phase); cosine += Double(value) * cos(phase)
                        ss += sin(phase) * sin(phase); cc += cos(phase) * cos(phase); sc += sin(phase) * cos(phase); samples += 1
                    }
                }
            }
            let rms = sqrt(energy / Double(samples))
            let a = (sine * cc - cosine * sc) / (ss * cc - sc * sc)
            let b = (cosine * ss - sine * sc) / (ss * cc - sc * sc)
            let residual = sqrt(max(0, (energy - a * sine - b * cosine) / energy))
            if frequency == 500 {
                precondition(peak <= 0.9 && rms > 0.15)
                print("EQ through actual limiter: boost, cut and bypass, peak", peak, "RMS", rms)
                engine.stop(); protection.stop()
                continue
            }
            precondition(frequency < 0 || residual < 0.03, "Steady sine distortion exceeded 3%: \(residual)")
            precondition(peak <= 0.9, "Peak ceiling exceeded: \(peak)")
            let gainErrorDB = 20 * log10(rms / (Double(amplitude) / sqrt(2)))
            if amplitude <= 0.7 { precondition(abs(gainErrorDB) < 0.1, "Unity gain changed") }
            print("Protection: \(frequency) Hz, input peak \(amplitude), output peak \(peak), RMS \(rms), residual \(residual)")
            engine.stop(); protection.stop()
        }
    }
}
