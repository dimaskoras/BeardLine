import Foundation

typealias V = SIMD3<Float>
typealias UV = SIMD2<Float>
struct Attachment {
    var triangle: Int?
    var indices = SIMD3<Int>()
    var weights = V.zero
    var local = V.zero
    func sample(_ vertices: [V]) -> V {
        guard triangle != nil else { return local }
        return vertices[indices.x]*weights.x + vertices[indices.y]*weights.y + vertices[indices.z]*weights.z
    }
}

struct Surface {
    let neutral: [V]
    let triangles: [Int]
    let uv: [UV]
    let height: Float
    let eye: Float
    let axis: Float
    let radius: Float
    let right: Float
    let chin: V
    private var cells = [Int:[Int]]()
    static func key(_ p: UV) -> Int { Int(floor(p.x*32)) + 256*Int(floor(p.y*32)) }
    init(vertices: [V], indices: [Int], pupil: V, rightSign: Float) {
        neutral = vertices
        triangles = indices
        let bottom = vertices.min { $0.y < $1.y } ?? V(0,-0.09,0.05)
        chin = bottom
        let h = max(0.04, pupil.y - bottom.y)
        let r = max(0.045, vertices.map { abs($0.x) }.max() ?? 0.075)
        let z = pupil.z + 0.012 - r*1.16
        height = h
        eye = pupil.y
        axis = z
        radius = r
        right = rightSign
        let coords = vertices.map { UV(rightSign * atan2($0.x,$0.z-z) / (.pi/2), (pupil.y-$0.y)/h) }
        uv = coords
        for i in stride(from: 0, to: indices.count, by: 3) {
            let a = coords[indices[i]], b = coords[indices[i+1]], c = coords[indices[i+2]]
            for x in Int(floor(min(a.x,b.x,c.x)*32))...Int(floor(max(a.x,b.x,c.x)*32)) {
                for y in Int(floor(min(a.y,b.y,c.y)*32))...Int(floor(max(a.y,b.y,c.y)*32)) {
                    cells[x+256*y, default: []].append(i)
                }
            }
        }
    }
    func bind(_ p: UV, neck: Float = 0) -> Attachment {
        func cross(_ a: UV,_ b: UV) -> Float { a.x*b.y-a.y*b.x }
        for i in cells[Self.key(p)] ?? [] {
            let ids = SIMD3(triangles[i],triangles[i+1],triangles[i+2])
            let a = uv[ids.x], b = uv[ids.y]-a, c = uv[ids.z]-a
            let det = cross(b,c)
            if abs(det) < 1e-9 { continue }
            let u = cross(p-a,c)/det, v = cross(b,p-a)/det
            if min(u,v,1-u-v) >= -0.00001 {
                return Attachment(triangle: i/3, indices: ids, weights: V(1-u-v,u,v))
            }
        }
        // Continue from the nearest boundary vertex to avoid a step at the jaw.
        var best = Float.infinity, index = 0
        for i in uv.indices {
            let d = uv[i]-p
            let s = d.x*d.x+d.y*d.y
            if s < best { best = s; index = i }
        }
        let base = neutral[index]
        let angle = p.x * (.pi/2)
        let depth = max(0,p.y-uv[index].y)
        let r = max(radius*0.52, hypot(base.x,base.z-axis) - min(depth,0.36)*height*0.85 + neck*min(1,depth*10))
        return Attachment(local: V(right*r*sin(angle),eye-p.y*height,axis+r*cos(angle)))
    }
}
struct Segment {
    let zone: Int
    let samples: [Attachment]
    let seam: Bool
}
extension Surface {
    func lines(_ mask: Mask, neck: Float) -> [Segment] {
        var result = [Segment]()
        for (i,z) in mask.expanded.enumerated() {
            let pts = z.points.map { UV(Float($0[0]),Float($0[1])) }
            for j in pts.indices {
                let a = pts[j], b = pts[(j+1)%pts.count]
                let n = max(1,Int(ceil(hypot(b.x-a.x,b.y-a.y)*40)))
                let samples = (0...n).map { bind(a+(b-a)*(Float($0)/Float(n)),neck: neck) }
                result.append(Segment(zone: i, samples: samples, seam: mask.symmetric && a.x == 0 && b.x == 0))
            }
        }
        return result
    }
}
