import Foundation
extension Surface {
    func shavingArea(neckDepth:Float) -> (Ring,Ring) {
        let half: [UV] = [UV(0,0.45),UV(0.18,0.44),UV(0.35,0.38),UV(0.52,0.28),
                          UV(0.72,0.13),UV(0.79,0.15),UV(0.79,0.46),UV(0.69,0.77),
                          UV(0.52,0.94),UV(0.36,1.12),UV(0.2,1.22),UV(0,1.26)]
        let field = ring(half + half.dropFirst().dropLast().reversed().map { UV(-$0.x,$0.y) },neck:neckDepth)
        let mouth = (0..<32).map { i -> UV in
            let a = Float(i)*Float.pi/16
            return UV(0.215*cos(a),0.625+0.09*sin(a))
        }
        return (field,ring(mouth,neck:0))
    }
}
#if canImport(CoreGraphics)
import CoreGraphics
@available(macOS 13.0, *)
struct BeardPaths {
    let retained: CGPath
    let solid: CGPath
    let dashed: CGPath
    let shave: CGPath?
    let reflection: CGPath
    init?(rings:[Ring], zone:Int?, field:Ring?, lips:Ring?, reflected:[Ring],
          vertices:[V], viewer:V, axis:Float, project:(V)->CGPoint) {
        let solid = CGMutablePath(), dashed = CGMutablePath()
        func polygon(_ ring: Ring, edges: Bool = false) -> CGPath {
            let visible = ring.visible(vertices:vertices,viewer:viewer,axis:axis)
            let path = CGMutablePath()
            guard visible.count > 2 else { return path }
            let points = visible.map { project($0.point) }
            guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return path }
            path.addLines(between:points)
            path.closeSubpath()
            if edges {
                var last: Bool?
                for i in points.indices {
                    let j = (i+1)%points.count
                    let low = visible[i].estimated || visible[j].estimated
                    let target = low ? dashed : solid
                    if low != last { target.move(to:points[i]) }
                    target.addLine(to:points[j])
                    last = low
                }
            }
            return path
        }
        var retained: CGPath?
        for ring in rings where zone == nil || ring.zone == zone {
            let path = polygon(ring,edges:true)
            if !path.isEmpty { retained = retained?.union(path) ?? path }
        }
        guard let retained else { return nil }

        self.retained = retained
        self.solid = solid
        self.dashed = dashed
        if let field, let lips {
            shave = polygon(field).subtracting(retained).subtracting(polygon(lips))
        } else { shave = nil }
        let mirror = CGMutablePath()
        for ring in reflected { mirror.addPath(polygon(ring)) }
        reflection = mirror
    }
    static func hatch(size:CGSize) -> CGPath {
        let hatch = CGMutablePath()
        for x in stride(from:-size.height,to:size.width,by:9) {
            hatch.move(to:CGPoint(x:x,y:size.height))
            hatch.addLine(to:CGPoint(x:x+size.height,y:0))
        }
        return hatch
    }
}
#endif
