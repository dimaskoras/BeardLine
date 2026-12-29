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
    func triangle(at p: UV) -> Attachment? {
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
        return nil
    }
    func bind(_ p: UV, neck: Float = 0) -> Attachment {
        if let root = triangle(at:p) { return root }
        // Blend nearby radial samples. A nearest-vertex lookup produces visible
        // steps when the jaw boundary moves from one mesh vertex to the next.
        var nearest = Float.infinity
        for q in uv {
            let d = q - p
            nearest = min(nearest,d.x*d.x+d.y*d.y)
        }
        var weight: Float = 0, radial: Float = 0, row: Float = 0
        let bandwidth = min(0.028,0.003 + nearest*0.20)
        for i in uv.indices {
            let d = uv[i]-p
            let delta = (d.x*d.x+d.y*d.y-nearest)/bandwidth
            if delta >= 1 { continue }
            let w = (1-delta)*(1-delta)
            radial += w*hypot(neutral[i].x,neutral[i].z-axis)
            row += w*uv[i].y
            weight += w
        }
        let depth = max(0,p.y-row/weight)
        let r = max(radius*0.5,radial/weight - min(depth,0.4)*height*0.85 + neck*min(1,depth*10))
        let angle = p.x * (.pi/2)
        return Attachment(local: V(right*r*sin(angle),eye-p.y*height,axis+r*cos(angle)))
    }
}
struct Ring {
    let zone: Int
    let samples: [Attachment]
    // Clip the far side BEFORE projection. Otherwise it folds across the visible cheek.
    func visible(vertices: [V], viewer: V, axis: Float) -> [(point: V, estimated: Bool)] {
        func facing(_ v: V) -> Float {
            v.x*(viewer.x-v.x)+(v.z-axis)*(viewer.z-v.z)
        }
        guard let end = samples.last else { return [] }
        var a = end.sample(vertices)
        var fa = facing(a)
        var output = [(V,Bool)]()
        for sample in samples {
            let b = sample.sample(vertices)
            let fb = facing(b)
            if (fa >= 0) != (fb >= 0) {
                output.append((a+(b-a)*(fa/(fa-fb)),true))
            }
            if fb >= 0 { output.append((b,sample.triangle == nil)) }
            a = b
            fa = fb
        }
        return output
    }
}
extension Surface {
    func ring(_ points: [UV],zone: Int = 0,neck: Float) -> Ring {
        var samples = [Attachment]()
        for j in points.indices {
            let a = points[j], b = points[(j+1)%points.count]
            let count = max(1,Int(ceil(hypot(b.x-a.x,b.y-a.y)*38)))
            for k in 0..<count {
                samples.append(bind(a+(b-a)*(Float(k)/Float(count)),neck:neck))
            }
        }
        return Ring(zone:zone,samples:samples)
    }
    func rings(_ mask: Mask,neck: Float) -> [Ring] {
        mask.zones.enumerated().flatMap { i,z in
            z.perimeters(symmetric:mask.symmetric).map { ring($0,zone:i,neck:neck) }
        }
    }
}
extension Zone {
    func perimeters(symmetric: Bool) -> [[UV]] {
        let p = points.map { UV(Float($0[0]),Float($0[1])) }
        guard symmetric,!p.isEmpty else { return [p] }
        // A shared edge on x=0 is internal. Join both halves before drawing
        // and skip that edge, even if the source polygon starts off-centre.
        let reflected = p.map { UV(-$0.x,$0.y) }
        for i in p.indices where p[i].x == 0 && p[(i+1)%p.count].x == 0 {
            let half = (1...p.count).map { p[(i+$0)%p.count] }
            return [half + half.dropFirst().dropLast().reversed().map { UV(-$0.x,$0.y) }]
        }
        return [p,reflected]
    }
}
struct PreviewMapping {
    let flip: Bool
    init(anchorRightX: CGFloat, anchorLeftX: CGFloat, override: Bool = false) {
        // In the captured portrait preview the anchor's right-eye reference
        // belongs on the left of the image. Resolve orientation only at calibration.
        flip = (anchorRightX > anchorLeftX) != override
    }
    func map(_ p: CGPoint,width: CGFloat) -> CGPoint {
        CGPoint(x:flip ? width-p.x : p.x,y:p.y)
    }
}
