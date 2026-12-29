import Foundation

struct Strand {
    let root: Attachment
    let zone: Int
    let uv: UV
    let growth: V
    let bend: V
    let tone: Int
    let silver: Double
    let rank: Double
    let thick: Bool
    let area: Int

    func visible(_ p: V, viewer: V, axis: Float) -> Bool {
        p.x*(viewer.x-p.x)+(p.z-axis)*(viewer.z-p.z) > 0
    }

    func length(_ mask: Mask) -> Float {
        let metres = Float(mask.zones[zone].mm)*0.001
        // Keep long central moustache strands above the upper lip.
        if uv.y < 0.6 && abs(uv.x) < 0.22 {
            return min(metres,max(0.0004,(0.545-uv.y)*0.075/max(0.01,-growth.y)))
        }
        return metres
    }
}

struct HairCache {
    private var entries = [(Mask, HairField)]()
    var count: Int { entries.count }

    static func key(_ mask: Mask) -> Mask {
        var shape = mask
        shape.name = ""
        for i in shape.zones.indices { shape.zones[i].mm = 0 }
        return shape
    }

    func lookup(_ key: Mask) -> HairField? {
        entries.first { $0.0 == key }?.1
    }

    mutating func insert(_ field: HairField, for key: Mask) {
        entries.removeAll { $0.0 == key }
        if entries.count >= 4 { entries.removeFirst() }
        entries.append((key,field))
    }
}

struct HairField {
    static let limit = 10500
    let strands: [Strand]
    static func allowed(_ p: UV) -> Bool {
        let x = abs(p.x)
        guard p.y >= 0.18, p.y <= 1, x < 0.86 else { return false }
        if p.y < 0.34 && x < 0.62 { return false }
        if p.y < 0.455 && x < 0.21 { return false }
        let mouth = UV(x/0.225,(p.y-0.625)/0.094)
        return (mouth*mouth).sum() > 1
    }

    init(mask: Mask, surface: Surface, cancelled: ()->Bool = { false }) {
        var roots = [Strand]()
        var occupied = Set<Int>()
        for (index,zone) in mask.zones.enumerated() {
            for poly in zone.perimeters(symmetric:mask.symmetric) {
                let xs = poly.map(\.x), ys = poly.map(\.y)
                let left = Int(floor((xs.min() ?? 0)*92))
                let right = Int(ceil((xs.max() ?? 0)*92))
                let top = Int(floor((ys.min() ?? 0)*92))
                let bottom = Int(ceil((ys.max() ?? 0)*92))
                for row in top..<bottom {
                    if cancelled() { strands = []; return }
                    for col in left..<right {
                        let key = row*256+col+128
                        if occupied.contains(key) { continue }
                        var seed = UInt32(key) &* 2654435761
                        func random() -> Float {
                            seed ^= seed << 13
                            seed ^= seed >> 17
                            seed ^= seed << 5
                            return Float(seed & 65535)/65536
                        }
                        let p = UV(Float(col)+random(),Float(row)+random())/92
                        guard Self.allowed(p) else { continue }
                        var inside = false, edge: Float = 1
                        var a = poly.last!
                        for b in poly {
                            let d = b-a
                            if (a.y > p.y) != (b.y > p.y) && p.x < a.x+(p.y-a.y)*d.x/d.y {
                                inside.toggle()
                            }
                            let t = min(1,max(0,((p-a)*d).sum()/max(1e-8,(d*d).sum())))
                            let e = p-a-d*t
                            edge = min(edge,(e*e).sum())
                            a = b
                        }
                        guard inside, random() < 0.32+sqrt(edge)*44,
                              let root = surface.triangle(at:p) else { continue }
                        occupied.insert(key)
                        let sign: Float = p.x*surface.right < 0 ? -1 : 1
                        let x = abs(p.x)
                        let normal = V(sin(p.x * .pi/2)*surface.right,0,cos(p.x * .pi/2))
                        var drift: Float = x < 0.24 ? -0.07 : -0.28
                        var down: Float = 1
                        if zone.type == .sideburn { drift = -0.09 }
                        if zone.type == .mustache && p.y < 0.59 {
                            drift = 0.88
                            down = x > 0.26 ? -0.24 : 0.36
                        }
                        let lateral = sign*drift+(random()-0.5)*0.38
                        let direction = V(lateral,-down,0)+normal*(0.11+random()*0.32)
                        let growth = direction*((0.73+random()*0.45)/max(0.5,length3(direction)))
                        let bend = normal*(0.07+random()*0.14)+V((random()-0.5)*0.18,0,0)
                        let area = Area.at(root.sample(surface.neutral),sign:surface.right,bottom:surface.chin.y)
                        roots.append(Strand(root:root,zone:index,uv:p,growth:growth,bend:bend,
                            tone:Int(random()*3),silver:Double(random()),rank:Double(random()),
                            thick:random()>0.6,area:area.rawValue))
                    }
                }
            }
        }
        strands = Array(roots.sorted { $0.rank < $1.rank }.prefix(Self.limit))
    }
}
