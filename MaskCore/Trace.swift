import Foundation

struct TraceClock {
    static let duration = 20
    private var start: Double?
    private var next = 0.0
    private var last = -Double.infinity
    mutating func sample(_ timestamp: Double) -> Int64? {
        guard timestamp.isFinite, timestamp > last else { return nil }
        if start == nil { start = timestamp }
        let elapsed = timestamp - (start ?? timestamp)
        guard elapsed + 0.001 >= next, elapsed < Double(Self.duration) else { return nil }
        last = timestamp
        next = (floor((elapsed+0.001)*15)+1)/15
        return Int64((elapsed*1_000_000).rounded())
    }
}

enum TraceData {
    // iOS is little endian. Do not write SIMD3 storage (it has a padding lane).
    static func mesh(_ vertices: [V], screen: [CGPoint]) -> Data {
        var values = [Float]()
        values.reserveCapacity(vertices.count*5)
        for (i,v) in vertices.enumerated() {
            values.append(v.x)
            values.append(v.y)
            values.append(v.z)
            let point = screen.indices.contains(i) ? screen[i] : nil
            values.append(point.map { Float($0.x) } ?? .nan)
            values.append(point.map { Float($0.y) } ?? .nan)
        }
        return values.withUnsafeBytes { Data($0) }
    }
    static func depth(_ base: UnsafeRawPointer, width: Int, height: Int, stride: Int) -> Data {
        let bytes = width*MemoryLayout<Float>.size
        guard width > 0, height > 0, stride >= bytes else { return Data() }
        var result = Data(capacity:bytes*height)
        for y in 0..<height {
            result.append(base.advanced(by:y*stride).assumingMemoryBound(to:UInt8.self),count:bytes)
        }
        return result
    }
}
