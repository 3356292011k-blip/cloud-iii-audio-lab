import Foundation

@main enum SpectrumTest {
    @MainActor static func main() {
        var previous = -1
        for hz in [60.0, 250, 1000, 4000, 12000] {
            let analyzer = SpectrumAnalyzer()!
            let input = (0..<4096).map { Float(0.3 * sin(2 * Double.pi * hz * Double($0)/48000)) }
            let opposite = input.map { -$0 }
            var result: [Float] = []
            for i in 0..<4 {
                let a = Array(input[(1024*i)..<(1024*i+1024)])
                let b = Array(opposite[(1024*i)..<(1024*i+1024)])
                analyzer.push(a,b,1024)
                result = analyzer.read(gain: 1, now: 1+Double(i)/30)
            }
            let peak = result.firstIndex(of: result.max()!)!
            precondition(peak > previous && result[peak] > 0.4 && result.allSatisfy { (0...1).contains($0) })
            previous = peak
            print("FFT", hz, "Hz ->", peak)
            for i in 0..<40 {
                result = analyzer.read(gain: 1, now: 1.15+Double(i)/30)
            }
            precondition(result.allSatisfy { $0 == 0 })
            analyzer.push(input, opposite, 4096)
            precondition(analyzer.read(gain: 0, now: 3).allSatisfy { $0 == 0 })
        }
    }
}
