import ARKit
import UIKit

// Fixed face-space cells, independent of the object covering the face.
// Only the visibility stencil changes when an object enters the image.
struct ShaveGrid {
    static let columns = 72, rows = 54
    let nodes: [Attachment]
    let axis: Float
    let rightSign: Float
    var stencil = DepthStencil()
    var clear = [Bool]()
    var stamp = -Double.infinity
    static func uv(_ x: Float,_ y: Float) -> UV {
        UV((x-36)/40,0.1+y/40)
    }
    init(_ surface: Surface, neck: Float) {
        axis = surface.axis
        rightSign = surface.right
        var points = [Attachment]()
        for y in 0...Self.rows {
            for x in 0...Self.columns {
                points.append(surface.bind(Self.uv(Float(x),Float(y)),neck:neck))
            }
        }
        nodes = points
    }
    mutating func measure(vertices: [V], time: Double, sample: (V)->Float?) {
        if time-stamp > 0.1 { stencil = DepthStencil() }
        stamp = time
        let points = nodes.map { $0.sample(vertices) }
        var values = [Float?]()
        for i in 0..<(Self.columns*Self.rows) {
            let j = i+i/Self.columns, k = j+Self.columns+1
            let center = (points[j]+points[j+1]+points[k]+points[k+1])*0.25
            values.append(sample(center))
        }
        clear = stencil.update(values)
    }
    func clip(_ camera: Camera, project: (V)->CGPoint) -> (CGPath?,String) {
        let step = camera.mode == .steps ? camera.currentStep : nil
        let mask = camera.mask
        // Restrict confidence and clipping to a neighbourhood of this zone.
        let bounds: CGRect? = step?.zone.map { index in
            let points = mask.zones[index].perimeters(symmetric:mask.symmetric).flatMap { $0 }
            var box = CGRect.null
            for q in points {
                box = box.union(CGRect(x:CGFloat(q.x),y:CGFloat(q.y),width:0.001,height:0.001))
            }
            return box.insetBy(dx:-0.045,dy:-0.045)
        }
        guard camera.lastTime-stamp <= 0.08, !clear.isEmpty else {
            return (nil,"Точность потеряна. Откройте датчики")
        }
        let path = CGMutablePath()
        let stride = Self.columns+1
        let points = nodes.map { $0.sample(camera.vertices) }
        let eye = camera.viewer
        var total = 0, visible = 0, good = 0
        var projected = [CGPoint?](repeating:nil,count:nodes.count)
        func screen(_ j: Int) -> CGPoint {
            if let p = projected[j] { return p }
            let p = project(points[j])
            projected[j] = p
            return p
        }
        let neckAvailable = camera.liveNeck != nil
        for i in clear.indices {
            let q = Self.uv(Float(i%Self.columns)+0.5,Float(i/Self.columns)+0.5)
            if let step {
                guard step.includes(q,mask:mask) else { continue }
                if let bounds, !bounds.contains(CGPoint(x:CGFloat(q.x),y:CGFloat(q.y))) { continue }
            } else if q.y > 1.27 { continue }
            total += 1
            let j = i+i/Self.columns
            let v = points[j]
            guard v.x*(eye.x-v.x)+(v.z-axis)*(eye.z-v.z) > 0 else { continue }
            visible += 1
            guard clear[i], q.y <= 1 || neckAvailable else { continue }
            good += 1
            let a = screen(j), b = screen(j+1), c = screen(j+stride+1), d = screen(j+stride)
            path.move(to:a)
            path.addLine(to:b)
            path.addLine(to:c)
            path.addLine(to:d)
            path.closeSubpath()
        }
        let neckMissing = step?.part == .neck && camera.liveNeck == nil
        let poor = visible*2 < total || good*100 < visible*35 || good < 8 || neckMissing
        var note = ""
        if poor || good*100 < visible*60 || visible*4 < total*3 {
            switch step?.part {
            case .left: note = eye.x*rightSign < 0 && visible*4 >= total*3 ? "Откройте левую щёку" : "Поверните голову вправо"
            case .right: note = eye.x*rightSign > 0 && visible*4 >= total*3 ? "Откройте правую щёку" : "Поверните голову влево"
            case .chin,.neck: note = "Приподнимите подбородок"
            default: note = "Смотрите прямо"
            }
        }
        if poor { return (nil,"Низкая точность. "+note) }
        return (path,note)
    }
}

extension Camera {
    var usesStencil: Bool { mode == .steps || mode == .shave }
    func updateZoom(_ surface: Surface, size: CGSize, screen: (V)->CGPoint) {
        guard mode == .steps else { return }
        var focus: CGPoint?
        if automatic, let step = currentStep {
            let q: UV
            switch step.part {
            case .left: q = UV(-0.49,0.54)
            case .right: q = UV(0.49,0.54)
            case .neck: q = UV(0,1.12)
            case .lip: q = UV(0,0.52)
            case .chin: q = UV(0,0.88)
            }
            focus = screen(surface.bind(q,neck:neckDepth).sample(vertices))
        }
        zoomState.update(center:focus,size:size,time:lastTime,locked:zoomLocked)
        let z = zoomState.scale
        view.transform = CGAffineTransform(a:z,b:0,c:0,d:z,tx:zoomState.shift.x,ty:zoomState.shift.y)
    }
}
