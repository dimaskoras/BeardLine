import Foundation

extension Surface {
    func adjusted(_ vertex: V, neck: V?) -> V {
        guard let neck, vertex.y < chin.y else { return vertex }
        let w = min(1,(chin.y-vertex.y)/0.023)*max(0,1-abs(vertex.x)/0.04)
        var point = vertex
        point.z += w*min(0.018,max(-0.018,neck.z-vertex.z))
        return point
    }
}

enum ShavePart: Int, CaseIterable {
    case left, right, neck, lip, chin
    var title: String { ["Левая щека","Правая щека","Шея","Усы","Подбородок"][rawValue] }

    // Same signed U as Surface and Area.at. A long beard crosses several parts.
    static func at(_ q: UV, kind: Kind = .beard) -> Self {
        if kind == .mustache { return .lip }
        if q.y > 1 { return .neck }
        if kind == .chin { return .chin }
        if kind != .sideburn && abs(q.x) <= 0.26 {
            return .chin
        }
        return q.x < 0 ? .left : .right
    }
}

struct ShaveStep: Equatable {
    let part: ShavePart
    let zone: Int?
    let mm: Double?
    func includes(_ q: UV, mask: Mask) -> Bool {
        if let zone {
            return ShavePart.at(q,kind:mask.zones[zone].type) == part
        }
        switch part {
        case .lip: return abs(q.x) <= 0.4 && (0.38...0.74).contains(q.y)
        case .chin: return abs(q.x) <= 0.35 && (0.54...1).contains(q.y)
        case .neck: return abs(q.x) <= 0.42 && (1...1.27).contains(q.y)
        case .left,.right: return ShavePart.at(q) == part
        }
    }
    var instruction: String {
        guard let mm else { return "Сбрить за контуром" }
        return mm == 0 ? "Сбрить до 0 мм" : "Подровнять до \(mm.formatted()) мм"
    }
    static func plan(_ mask: Mask) -> [Self] {
        var groups = [ShavePart:[Int]]()
        for (i,z) in mask.zones.enumerated() {
            var parts = Set<ShavePart>()
            for polygon in z.perimeters(symmetric:mask.symmetric) {
                for j in polygon.indices {
                    let a = polygon[j], b = polygon[(j+1)%polygon.count]
                    let n = max(1,Int(ceil(length3(V(b-a,0))*60)))
                    for k in 0..<n {
                        let q = a+(b-a)*((Float(k)+0.5)/Float(n))
                        parts.insert(.at(q,kind:z.type))
                    }
                }
            }
            for part in parts { groups[part,default:[]].append(i) }
        }
        return ShavePart.allCases.flatMap { part -> [Self] in
            guard let ids = groups[part] else { return [] }
            return [Self(part:part,zone:nil,mm:nil)] + ids.map {
                Self(part:part,zone:$0,mm:mask.zones[$0].mm)
            }
        }
    }
}

struct ShaveZoom {
    var scale: CGFloat = 1
    var shift = CGPoint.zero
    private var target = CGPoint.zero
    private var last = -Double.infinity
    mutating func update(center: CGPoint?, size: CGSize, time: Double, locked: Bool) {
        let dt = min(0.06,max(0,time-last))
        last = time
        guard !locked else { return }
        let goal: CGFloat = center == nil ? 1 : 1.65
        let a = CGFloat(1-exp(-dt*7))
        scale += (goal-scale)*a
        if abs(scale-goal) < 0.001 { scale = goal }
        func clamp(_ x: CGFloat,_ dimension: CGFloat) -> CGFloat {
            let limit = dimension*(scale-1)/2
            return max(-limit,min(limit,x))
        }
        if let center {
            let next = CGPoint(x:(size.width/2-center.x)*goal,y:(size.height/2-center.y)*goal)
            if hypot(next.x-target.x,next.y-target.y) > 16 { target = next }
        } else { target = .zero }
        shift.x = clamp(shift.x+(target.x-shift.x)*a,size.width)
        shift.y = clamp(shift.y+(target.y-shift.y)*a,size.height)
    }
}

struct PromptGate {
    private var previous = ""
    private var last = -Double.infinity
    private var loss = -Double.infinity
    mutating func allow(_ phrase: String, lost: Bool, time: Double) -> Bool {
        guard !phrase.isEmpty, previous != phrase,
              time-last >= (lost ? 0.8 : 2.8), !lost || time-loss >= 12 else { return false }
        previous = phrase
        last = time
        if lost { loss = time }
        return true
    }
}

// Input in metres along the camera Z axis. Never treat a foreground return
// as evidence of a blade. Block immediately and require two clear maps to reopen.
struct DepthStencil {
    private var blocked = Set<Int>()
    mutating func update(_ residuals: [Float?]) -> [Bool] {
        var next = Set<Int>()
        let result = residuals.indices.map { i -> Bool in
            guard let r = residuals[i], r.isFinite, (-0.008...0.018).contains(r) else {
                next.insert(i)
                return false
            }
            return !blocked.contains(i)
        }
        blocked = next
        return result
    }
    static func residual(_ samples: [Float], expected: Float) -> Float? {
        let valid = samples.filter { $0.isFinite && $0 > 0.12 && $0 < 1.2 }.sorted()
        guard valid.count >= 3 else { return nil }
        return valid[valid.count/2]-expected
    }
}

// Experimental evidence contract. No verified device-specific model ships.
struct EdgeEvidence {
    var registered: Bool
    var confidence: Float
    var stableFrames: Int
    var distanceMM: Float?
    var warn: Bool {
        guard registered, confidence >= 0.97, confidence <= 1, stableFrames >= 3,
              let distanceMM else { return false }
        return (0...4).contains(distanceMM)
    }
}
