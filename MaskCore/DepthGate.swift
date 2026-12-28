import Foundation

struct DepthGate {
    private(set) var lastMap = -Double.infinity
    private(set) var lastGood = -Double.infinity
    private(set) var matches = 0
    private(set) var count = 0
    private(set) var distance: Float = 0
    private var consecutive = 0
    static let maxAge: Double = 0.38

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
        guard total >= 24, matches*100 >= total*55 else { return }
        distance = accepted.sorted()[matches/2]
        lastGood = min(timestamp,now)
        consecutive = min(2,consecutive+1)
    }
}
