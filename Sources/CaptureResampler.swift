import AVFoundation

/// Converts the tap's stereo Float32 frames on a worker thread. The effects
/// and DTS bridge still receive planar 48 kHz audio in their usual blocks.
final class CaptureResampler {
    private let converter: AVAudioConverter
    private let input: AVAudioPCMBuffer
    private let output: AVAudioPCMBuffer

    init(sampleRate: Double) throws {
        let block: AVAudioFrameCount = 512
        guard let source = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let target = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2),
              let converter = AVAudioConverter(from: source, to: target),
              let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: block),
              let output = AVAudioPCMBuffer(pcmFormat: target,
                  frameCapacity: AVAudioFrameCount(ceil(Double(block) * 48000 / sampleRate)) + 64) else {
            throw AudioFailure(message: "无法准备采样率转换")
        }
        self.converter = converter
        self.input = input
        self.output = output
    }

    func convertAvailable(from source: OpaquePointer, to target: OpaquePointer) throws -> Bool {
        let channels = input.floatChannelData!
        guard HSPopPlanar(source, channels[0], channels[1], Int(input.frameCapacity)) else { return false }
        input.frameLength = input.frameCapacity
        output.frameLength = 0
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { [input] _, state in
            if supplied {
                state.pointee = .noDataNow
                return nil
            }
            supplied = true
            state.pointee = .haveData
            return input
        }
        if status == .error {
            if let error { throw error }
            throw AudioFailure(message: "采样率转换失败")
        }
        if output.frameLength > 0, let channels = output.floatChannelData {
            _ = HSPushPlanar(target, channels[0], channels[1], Int(output.frameLength))
        }
        return true
    }
}
