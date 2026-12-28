import UIKit
import ARKit

extension Camera {
    func render(_ project: (V)->CGPoint) {
        guard let surface else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let size = view.bounds.size
        fill.path = nil; mirror.path = nil; wire.path = nil
        stripes.isHidden = true
        keep.path = nil
        ink.path = nil; estimated.path = nil
        guard mode != .images else { return }

        guard let paths = BeardPaths(rings:rings,zone:mode == .zones ? zone % mask.zones.count : nil,
            field:mode == .shave ? field : nil,lips:lips,reflected:mode == .symmetry ? reflected : [],
            vertices:vertices,viewer:viewer,axis:surface.axis,project:project) else { return }
        keep.path = paths.retained
        ink.isHidden = false
        estimated.isHidden = false
        ink.path = paths.solid
        estimated.path = paths.dashed
        if let region = paths.shave {
            fill.path = region
            if size != stripeSize {
                stripeSize = size
                stripes.frame = view.bounds
                stripeClip.frame = stripes.bounds
                stripes.path = BeardPaths.hatch(size:size)
            }
            stripeClip.path = region
            stripes.isHidden = false
        }
        if mode == .symmetry {
            let path = CGMutablePath()
            path.addPath(paths.reflection)
            if mask.symmetric {
                path.move(to:project(V(0,surface.eye,surface.axis+surface.radius)))
                path.addLine(to:project(surface.chin))
            }
            mirror.path = path
        }
        if debug {
            let path = CGMutablePath()
            let pts = vertices.map(project)
            let ids = surface.triangles
            for i in stride(from:0,to:ids.count,by:3) {
                path.move(to:pts[ids[i]])
                path.addLine(to:pts[ids[i+1]])
                path.addLine(to:pts[ids[i+2]])
            }
            wire.path = path
        }
    }
}
