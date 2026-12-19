import Accelerate
import Foundation

/// The mixer's existing tap is the sole writer. Only visible UI reads from
/// this separate queue, so a late frame never makes playback wait.
final class SpectrumAnalyzer {
    static let count = 32
    private static let n = 4096
    private let queue: OpaquePointer
    private let setup: FFTSetup
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
    private var left = [Float](repeating: 0, count: n)
    private var right = [Float](repeating: 0, count: n)
    private var re = [Float](repeating: 0, count: n)
    private var im = [Float](repeating: 0, count: n)
    private var target = [Float](repeating: 0, count: count)
    private var bars = [Float](repeating: 0, count: count)
    private var lastRead = -1.0
    private var lastData = -1.0
    private var filled = 0
    private static let edges: [Int] = {
        var edges = [3]
        for i in 1...count {
            let bin = Int((3 * pow(512.0, Double(i) / Double(count))).rounded())
            edges.append(max(edges.last! + 1, bin))
        }
        return edges
    }()

    init?() {
        guard let q = HSCreateQueue() else { return nil }
        guard let fft = vDSP_create_fftsetup(12, FFTRadix(kFFTRadix2)) else {
            HSDestroyQueue(q)
            return nil
        }
        queue = q
        setup = fft
    }
    deinit {
        HSDestroyQueue(queue)
        vDSP_destroy_fftsetup(setup)
    }

    func push(_ l: UnsafePointer<Float>, _ r: UnsafePointer<Float>, _ frames: Int) {
        _ = HSPushPlanar(queue, l, r, frames)
    }

    private func analyze(_ n: Int) {
        // Pack L and R into one complex FFT. Summing the two mirror-bin
        // powers keeps anti-phase stereo audible in the display.
        vDSP.multiply(left, window, result: &re)
        vDSP.multiply(right, window, result: &im)
        re.withUnsafeMutableBufferPointer { a in
            im.withUnsafeMutableBufferPointer { b in
                var complex = DSPSplitComplex(realp: a.baseAddress!, imagp: b.baseAddress!)
                vDSP_fft_zip(setup, &complex, 1, 12, FFTDirection(FFT_FORWARD))
            }
        }
        let norm = 4 / Float(n * n)
        for band in target.indices {
            var power: Float = 0
            for k in Self.edges[band]..<Self.edges[band+1] {
                let j = n-k
                power += re[k]*re[k] + im[k]*im[k] + re[j]*re[j] + im[j]*im[j]
            }
            target[band] = power.isFinite ? power * norm : 0
        }
    }

    @MainActor func read(gain: Float, now: Double = ProcessInfo.processInfo.systemUptime) -> [Float] {
        let dt = now - lastRead
        if dt < 0.012 { return bars }
        lastRead = now
        let n = Self.n
        var available = HSAvailableFrames(queue)
        if dt > 0.35 {
            filled = 0
            bars = Array(repeating: 0, count: Self.count)
            lastData = -1
            // Discard audio accumulated while hidden.
            if available == 8192 {
                _ = HSPopPlanar(queue, &left, &right, n)
                _ = HSPopPlanar(queue, &left, &right, n)
                return bars
            }
        }
        while available > 0 {
            let take = min(n, available)
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    let a = l.baseAddress!, b = r.baseAddress!
                    if take < n {
                        memmove(a, a + take, (n - take) * MemoryLayout<Float>.stride)
                        memmove(b, b + take, (n - take) * MemoryLayout<Float>.stride)
                    }
                    _ = HSPopPlanar(queue, a + (n - take), b + (n - take), take)
                    for i in (n - take)..<n {
                        if !a[i].isFinite { a[i] = 0 }
                        if !b[i].isFinite { b[i] = 0 }
                    }
                }
            }
            available -= take
            filled = min(n, filled + take)
            if available == 0 && filled == n {
                analyze(n)
                lastData = now
            }
        }
        for i in bars.indices {
            let power = now-lastData < 0.18 ? target[i]*gain*gain : 0
            let height = min(1, max(0, (10*log10(max(1e-10, power))+68)/65))
            let rate = height > bars[i] ? 0.036 : 0.15
            bars[i] += (height - bars[i]) * Float(1 - exp(-dt / rate))
            if bars[i] < 0.005 { bars[i] = 0 }
        }
        return bars
    }
}
