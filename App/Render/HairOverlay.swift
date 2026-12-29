import ARKit
import UIKit

final class HairOverlay {
    let backdrop = CALayer()
    let layer = CALayer()
    private let strokes = (0..<12).map { _ in CAShapeLayer() }
    private let clip = CAShapeLayer()
    private let queue = OperationQueue()
    private var cache = HairCache()
    private var frozenLook: Look?
    private var protection: Ring?
    private var fastFrames = 0
    private var pending: Mask?
    private var generation = 0
    private var lastDraw = -1.0
    private var budget = 1.0
    var ambient = 1.0

    init() {
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        for line in strokes {
            line.fillColor = nil
            line.lineCap = .round
            layer.addSublayer(line)
        }
        clip.fillRule = .evenOdd
        layer.mask = clip
    }

    func clear() {
        generation += 1
        queue.cancelAllOperations()
        pending = nil
        cache = HairCache()
        frozenLook = nil
        protection = nil
        layer.isHidden = true
        for line in strokes { line.path = nil }
        backdrop.contents = nil
    }

    private func field(_ mask: Mask, surface: Surface) -> HairField? {
        // Length and colour changes reuse attachments.
        let shape = HairCache.key(mask)
        if let hit = cache.lookup(shape) { return hit }
        guard pending != shape else { return nil }
        pending = shape
        generation += 1
        let request = generation
        queue.cancelAllOperations()
        let job = BlockOperation()
        let key = shape
        job.addExecutionBlock { [weak self,weak job] in
            let field = HairField(mask:key,surface:surface,cancelled:{ job?.isCancelled != false })
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == request else { return }
                self.pending = nil
                self.cache.insert(field,for:key)
            }
        }
        queue.addOperation(job)
        return nil
    }

    func draw(_ camera: Camera, surface: Surface, project: (V)->CGPoint) {
        if camera.frozen && !camera.original && !layer.isHidden && frozenLook == camera.fitting.selected { return }
        guard !camera.original, let field = field(camera.fitting.selected.mask,surface:surface) else {
            layer.isHidden = true
            return
        }
        let start = CACurrentMediaTime()
        let heat = ProcessInfo.processInfo.thermalState
        let hot = heat == .serious || heat == .critical
        if !camera.frozen && !layer.isHidden && start-lastDraw < (hot ? 0.045 : 0.015) { return }
        lastDraw = start
        let lod = min(budget,heat == .critical ? 0.16 : hot ? 0.34 : heat == .fair ? 0.72 : 1)
        let look = camera.previewLook
        let h = look.hair
        let paths = strokes.map { _ in CGMutablePath() }
        let quality = camera.quality.map { $0.coverage > 0.18 && $0.confidence > 0.32 }
        let limits = look.mask.zones.indices.map { (h.zoneDensity[$0] ?? h.density)*lod }
        let vertices = camera.vertices
        let blocked = camera.obstructed
        for s in field.strands {
            if s.rank >= lod { break }
            guard s.rank < limits[s.zone], quality[s.area] else { continue }
            let ids = s.root.indices
            if blocked.contains(ids.x) || blocked.contains(ids.y) || blocked.contains(ids.z) { continue }
            let p = s.root.sample(vertices)
            guard s.visible(p,viewer:camera.viewer,axis:surface.axis) else { continue }
            let length = s.length(look.mask)
            if length <= 0 { continue }
            let tip = p+s.growth*length
            let bucket = s.tone+(s.silver < h.gray ? 3 : 0)+(s.thick ? 6 : 0)
            let path = paths[bucket]
            path.move(to:project(p))
            if length > 0.004 && lod > 0.4 {
                path.addQuadCurve(to:project(tip),control:project((p+tip)*0.5+s.bend*length))
            } else { path.addLine(to:project(tip)) }
        }
        layer.frame = camera.view.bounds
        clip.frame = layer.bounds
        let region = CGMutablePath()
        region.addRect(layer.bounds)
        // Protect the bridge, nose and typical glasses area even for imported masks.
        if protection == nil {
            let half: [UV] = [UV(0,-0.16),UV(0.61,-0.16),UV(0.64,0.18),UV(0.55,0.28),
                              UV(0.22,0.29),UV(0.15,0.435),UV(0,0.45)]
            let other = half.dropFirst().dropLast().reversed().map { UV(-$0.x,$0.y) }
            protection = surface.ring(half+other,neck:0)
        }
        for ring in [camera.lips,protection].compactMap({ $0 }) {
            let points = ring.visible(vertices:vertices,viewer:camera.viewer,axis:surface.axis).map { project($0.point) }
            if points.count > 2 { region.addLines(between:points); region.closeSubpath() }
        }
        clip.path = region
        for i in strokes.indices {
            let line = strokes[i]
            let gray = i%6 >= 3
            let gain = (0.76+Double(i%3)*0.24)*ambient
            func channel(_ c: Double) -> CGFloat { CGFloat(min(1,(gray ? 0.73 : c)*gain+0.016)) }
            line.strokeColor = UIColor(red:channel(h.red),green:channel(h.green),blue:channel(h.blue),alpha:0.83).cgColor
            line.lineWidth = CGFloat((i >= 6 ? 0.88 : 0.49)/sqrt(max(0.35,lod)))
            line.path = paths[i]
        }
        frozenLook = camera.frozen ? look : nil
        layer.isHidden = false
        let cost = CACurrentMediaTime()-start
        fastFrames = cost < 0.004 ? fastFrames+1 : 0
        if cost > 0.007 { budget = max(0.18,budget*0.78) }
        else if fastFrames >= 24 { budget = min(1,budget+0.05); fastFrames = 0 }
    }
}

extension Camera {
    func freeze() {
        finishTrace()
        guard mode == .tryOn, stable >= 5, depthReady, depth.valid(at:lastTime),
              CACurrentMediaTime()-lastTime < DepthGate.maxAge, project != nil else {
            photoError = "Для сравнения верните лицо в кадр и дождитесь TrueDepth"
            return
        }
        pinPreview()
        hair.layer.isHidden = true
        let photo = view.snapshot()
        guard let image = photo.cgImage else { photoError = "Не удалось получить кадр"; return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hair.backdrop.frame = view.bounds
        hair.backdrop.contents = image
        CATransaction.commit()
        frozen = true
        original = true
    }

    func resumeLive() {
        frozen = false
        original = false
        hair.backdrop.contents = nil
        hair.layer.isHidden = true
        lastTime = -1
    }
}
