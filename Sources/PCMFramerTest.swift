import Foundation

@main enum PCMFramerTest {
    static func main() {
        var all = Data()
        let packets = 300
        for p in 0..<packets {
            let l = (0..<1024).map { Float(p * 1024 + $0) }
            let r = l.map { -$0 }
            l.withUnsafeBytes { all.append(contentsOf: $0) }
            r.withUnsafeBytes { all.append(contentsOf: $0) }
        }
        for sizes in [[8192], [3, 8191, 17, 65536, 1, 12000], [16384, 4096, 4096]] {
            var framer = PlanarPCMFramer()
            var offset = 0, received = 0, chunk = 0
            while offset < all.count {
                let end = min(all.count, offset + sizes[chunk % sizes.count])
                framer.append(all.subdata(in: offset..<end)) { l, r in
                    for i in 0..<1024 {
                        precondition(l[i] == Float(received * 1024 + i))
                        precondition(r[i] == -l[i])
                    }
                    received += 1
                }
                offset = end; chunk += 1
            }
            precondition(received == packets)
        }
        print("PCM framing: fragmented and coalesced packets preserved 921600 stereo frames without index traps")
    }
}
