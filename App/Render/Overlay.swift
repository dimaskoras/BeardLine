import UIKit
import simd
import ARKit
import QuartzCore
extension Camera {
    func render(_ project: (V)->CGPoint) {
        let solid = UIBezierPath(), dashed = UIBezierPath()
        for line in segments where !line.seam {
            if mode == .zones && line.zone / (mask.symmetric ? 2 : 1) != zone % mask.zones.count { continue }
            var last: CGPoint?
            var low = false
            for a in line.samples {
                let v = a.sample(vertices)
                if let surface {
                    let normal = V(v.x,0,v.z-surface.axis)
                    if simd_dot(normal,viewer-v) < 0 { last = nil; continue }
                }
                let point = project(v)
                if let last {
                    let stroke = low || a.triangle == nil ? dashed : solid
                    stroke.move(to: last)
                    stroke.addLine(to: point)
                }
                last = point
                low = a.triangle == nil
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.path = nil; mirror.path = nil; wire.path = nil
        if mode == .shave {
            var field = UIBezierPath()
            for (i,a) in fieldPoints.enumerated() {
                let p = project(a.sample(vertices))
                if i == 0 { field.move(to:p) } else { field.addLine(to:p) }
            }
            field.close()
            var keep = CGMutablePath() as CGPath
            for group in Dictionary(grouping:segments,by: \.zone).values {
                let poly = CGMutablePath()
                poly.addLines(between:group.flatMap { $0.samples.map { project($0.sample(vertices)) } })
                poly.closeSubpath()
                keep = keep.union(poly,using:.winding)
            }
            field = UIBezierPath(cgPath:field.cgPath.subtracting(keep,using:.winding))
            fill.path = field.cgPath
        }
        if mode == .symmetry {
            let path = UIBezierPath()
            for line in reflected {
                for (i,a) in line.samples.enumerated() {
                    let p = project(a.sample(vertices))
                    if i == 0 { path.move(to:p) } else { path.addLine(to:p) }
                }
            }
            mirror.path = path.cgPath
        }
        if debug,let surface {
            let path = UIBezierPath()
            let pts = vertices.map(project)
            let ids = surface.triangles
            for i in stride(from:0,to:ids.count,by:3) {
                path.move(to:pts[ids[i]])
                path.addLine(to:pts[ids[i+1]])
                path.addLine(to:pts[ids[i+2]])
            }
            wire.path = path.cgPath
        }
        ink.isHidden = false
        estimated.isHidden = false
        ink.path = solid.cgPath
        estimated.path = dashed.cgPath
        CATransaction.commit()
    }
}
