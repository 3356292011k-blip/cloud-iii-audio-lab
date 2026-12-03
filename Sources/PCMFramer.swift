import Foundation

struct PlanarPCMFramer {
    private var pending = Data()
    private var left = [Float](repeating: 0, count: 1024)
    private var right = [Float](repeating: 0, count: 1024)

    mutating func append(_ data: Data, consume: (UnsafePointer<Float>, UnsafePointer<Float>) -> Void) {
        pending.append(data)
        while pending.count >= 8192 {
            // Data.removeFirst advances startIndex. Zero-based ranges are invalid
            // on subsequent packets and trap inside DataProtocol.copyBytes.
            let start = pending.startIndex
            _ = left.withUnsafeMutableBytes { pending.copyBytes(to: $0, from: start..<start + 4096) }
            _ = right.withUnsafeMutableBytes { pending.copyBytes(to: $0, from: start + 4096..<start + 8192) }
            left.withUnsafeBufferPointer { l in
                right.withUnsafeBufferPointer { r in consume(l.baseAddress!, r.baseAddress!) }
            }
            pending.removeFirst(8192)
        }
        if pending.isEmpty { pending.removeAll(keepingCapacity: true) }
        else if pending.startIndex > 65536 { pending = Data(pending) }
    }
}
