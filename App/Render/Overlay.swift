import UIKit
import ARKit

enum GuideStyle: String, CaseIterable {
    case line = "Линия", fill = "Заливка", hatch = "Штриховка"
}
enum GuideTint: String, CaseIterable {
    case mint = "Мятный", white = "Белый", blue = "Голубой"
    var color: UIColor {
        switch self {
        case .mint: return UIColor(red:0.12,green:1,blue:0.77,alpha:1)
        case .white: return .white
        case .blue: return .cyan
        }
    }
}

extension Camera {
    func render(_ project: (V)->CGPoint) {
        guard let surface else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let size = view.bounds.size
        fill.path = nil; mirror.path = nil; wire.path = nil
        stripes.isHidden = true
        dots.path = nil; deviations.path = nil; missing.path = nil
        markings.frame = view.bounds
        markings.mask = nil
        contrast.path = nil
        keep.path = nil
        ink.path = nil; estimated.path = nil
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
            let measured = CGMutablePath()
            for i in depthSamples where pts.indices.contains(i) {
                let p = pts[i]
                measured.addEllipse(in:CGRect(x:p.x-1.8,y:p.y-1.8,width:3.6,height:3.6))
            }
            dots.path = measured
            let bad = CGMutablePath(), empty = CGMutablePath()
            for i in deviationIDs where pts.indices.contains(i) {
                let p = pts[i]
                bad.addRect(CGRect(x:p.x-2,y:p.y-2,width:4,height:4))
            }
            for i in missingIDs where pts.indices.contains(i) {
                let p = pts[i]
                empty.addRect(CGRect(x:p.x-2,y:p.y-0.8,width:4,height:1.6))
            }
            deviations.path = bad
            missing.path = empty
        }
        if mode == .tryOn {
            hair.draw(self,surface:surface,project:project)
            return
        }
        hair.layer.isHidden = true
        guard mode != .images else { return }

        let step = mode == .steps ? currentStep : nil
        if mode == .steps && step == nil { return }
        if usesStencil {
            guard let grid else { return }
            let (clip,note) = grid.clip(self,project:project)
            if guide != note { guide = note }
            if uncertain != (clip == nil) { uncertain = clip == nil }
            guard let clip else { return }
            stencilLayer.frame = markings.bounds
            stencilLayer.path = clip
            markings.mask = stencilLayer
        }
        let selected = mode == .zones ? zone % mask.zones.count : step?.zone
        guard let paths = BeardPaths(rings:rings,zone:selected,
            field:usesStencil && selected == nil ? field : nil,lips:lips,reflected:mode == .symmetry ? reflected : [],
            vertices:vertices,viewer:viewer,axis:surface.axis,project:project) else { return }
        let remove = step?.mm == 0 && !leave
        let width = usesStencil ? CGFloat(lineWidth)/zoomState.scale : 2.5
        ink.lineWidth = width
        ink.strokeColor = (remove ? UIColor.systemRed : usesStencil ? tint.color : GuideTint.mint.color).cgColor
        estimated.strokeColor = UIColor.systemOrange.cgColor
        estimated.lineWidth = width+0.5
        if usesStencil {
            contrast.lineWidth = width+2/zoomState.scale
            contrast.path = paths.solid
        }
        if !remove && (!usesStencil || style != .line) { keep.path = paths.retained }
        ink.isHidden = false
        estimated.isHidden = false
        ink.path = paths.solid
        estimated.path = paths.dashed
        if let region = remove ? paths.retained : paths.shave, style != .line {
            if style == .fill || mode == .shave { fill.path = region }
            if size != stripeSize {
                stripeSize = size
                stripes.frame = view.bounds
                stripeClip.frame = stripes.bounds
                stripes.path = BeardPaths.hatch(size:size)
            }
            stripeClip.path = region
            stripes.isHidden = style != .hatch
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
    }
}
