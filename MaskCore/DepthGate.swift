import Foundation

struct DepthGate {
    private(set) var lastMap = -Double.infinity
    private(set) var lastGood = -Double.infinity
    private(set) var matches = 0
    private(set) var count = 0
    private(set) var distance: Float = 0
    private var consecutive = 0
    static let maxAge: Double = 0.15

    func valid(at time: Double) -> Bool {
        consecutive >= 2 && time >= lastGood && time-lastGood <= Self.maxAge
    }
    static func agrees(_ depth: Float,expected: Float) -> Bool {
        depth.isFinite && depth > 0.12 && depth < 1.2 && abs(depth-expected) < 0.045
    }
    mutating func record(timestamp: Double, now: Double, accepted: [Float], total: Int) {
        guard timestamp.isFinite,timestamp > lastMap,now-timestamp <= Self.maxAge,
              timestamp <= now+0.025 else { return }
        if now-lastGood > Self.maxAge { consecutive = 0 }
        lastMap = timestamp
        count = total
        matches = accepted.count
        guard total >= 24, matches*100 >= total*55 else { consecutive = 0; return }
        distance = accepted.sorted()[matches/2]
        lastGood = min(timestamp,now)
        consecutive = min(2,consecutive+1)
    }
}

struct NeckHistory {
    private var recent = [V]()
    mutating func update(_ points: [V],chin: V) -> V? {
        guard points.count >= 7 else { recent = []; return nil }
        let sorted = points.sorted { $0.z < $1.z }
        let p = sorted[sorted.count/2]
        guard p.y < chin.y-0.007, p.y > chin.y-0.06,
              p.z < chin.z-0.003, p.z > chin.z-0.075,
              sorted[sorted.count-2].z-sorted[1].z < 0.016 else { recent = []; return nil }
        if let last = recent.last, length3(p-last) > 0.012 { recent = [] }
        recent.append(p)
        if recent.count > 3 { recent.removeFirst() }
        guard recent.count == 3 else { return nil }
        return recent.reduce(.zero,+)/3
    }
}
