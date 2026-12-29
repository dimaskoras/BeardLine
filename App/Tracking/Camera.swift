import SwiftUI
import ARKit
import AVFoundation

final class Camera: NSObject, ObservableObject, ARSCNViewDelegate {
    let view = ARSCNView(frame: .zero)
    @Published var status = "Ищу лицо"
    @Published var mask = Mask.basic {
        didSet { steps = ShaveStep.plan(mask); stepIndex = 0; leave = false }
    }
    var steps = ShaveStep.plan(.basic)
    @Published var stepIndex = 0 {
        didSet { if stepIndex != oldValue { guide = ""; uncertain = false } }
    }
    @Published var leave = false
    var currentStep: ShaveStep? { steps.indices.contains(stepIndex) ? steps[stepIndex] : nil }
    @Published var automatic = true
    @Published var zoomLocked = false
    @Published var spoken = false
    @Published var guide = ""
    @Published var uncertain = false
    @Published var lineWidth = 1.5
    @Published var tint = GuideTint.mint
    @Published var style = GuideStyle.hatch
    var zoomState = ShaveZoom()
    var grid: ShaveGrid?
    let markings = CALayer(), stencilLayer = CAShapeLayer(), contrast = CAShapeLayer()
    var timer: CADisplayLink?
    var depth = DepthGate()
    var depthSamples = [Int]()
    var lastDepthLabel = -1.0
    @Published var depthReady = false
    @Published var depthLabel = "TrueDepth · поиск"
    @Published var depthDetails = ""
    let dots = CAShapeLayer(), missing = CAShapeLayer(), deviations = CAShapeLayer()
    var missingIDs = [Int](), deviationIDs = [Int]()
    let hair = HairOverlay()
    var obstructed = Set<Int>()
    @Published var fitting = Fitting() {
        didSet {
            if oldValue.selected.hair.source != fitting.selected.hair.source {
                sampledColor = nil
                nextSample = 0
                colorFound = false
            }
        }
    }
    @Published var sampledColor: HairColor?
    @Published var colorFound = false
    var nextSample = 0.0
    var previewLook: Look {
        var item = fitting.selected
        if !frozen, item.hair.source != nil, let sampledColor {
            item.hair.apply(sampledColor)
        }
        return item
    }
    func pinPreview() {
        var item = previewLook
        item.hair.source = nil
        fitting.pin(item)
    }
    @Published var frozen = false
    @Published var original = false
    let ink = CAShapeLayer()
    let fill = CAShapeLayer(), mirror = CAShapeLayer(), wire = CAShapeLayer()
    @Published var mode = Mode.shave {
        didSet {
            if oldValue == .tryOn && mode != .tryOn {
                if frozen { resumeLive() }
                hair.clear()
            }
            if mode != oldValue {
                zoomState = ShaveZoom()
                zoomLocked = false
                guide = ""
                uncertain = false
                if mode == .steps { stepIndex = 0; leave = false }
            }
            if mode != .chin { view.transform = .identity }
        }
    }
    @Published var zone = 0
    @Published var gestures = false
    @Published var sensitivity: Float = 0.5
    @Published var debug = false
    @Published var trace: TraceWriter?
    @Published var packing = false
    @Published var traces = [URL]()
    @Published var traceNote = ""
    var traceStart = Date()
    @Published var fps = 0
    @Published var comparing = false
    @Published var photoError = ""
    @Published var before = UIImage(contentsOfFile:Library.folder.appending(path:"before.jpg").path)
    @Published var after = UIImage(contentsOfFile:Library.folder.appending(path:"after.jpg").path)
    var lastAction = 0.0, clock = 0.0
    var count = 0
    var gate = GestureGate()
    var editing = false
    var field: Ring?
    var lips: Ring?
    var reflected = [Ring]()
    var mapping: PreviewMapping?
    @Published var reverseOverlay = false { didSet { mapping = nil } }
    let keep = CAShapeLayer(), stripes = CAShapeLayer(), stripeClip = CAShapeLayer()
    var stripeSize = CGSize.zero
    var requesting = false
    var active = false
    override init() {
        super.init()
        view.delegate = self
        ink.fillColor = nil
        let mint = UIColor(red:0.12,green:1,blue:0.77,alpha:1)
        ink.strokeColor = mint.cgColor
        ink.lineWidth = 2.5
        ink.lineJoin = .round
        ink.lineCap = .round
        keep.fillColor = mint.withAlphaComponent(0.34).cgColor
        fill.fillColor = UIColor.systemRed.withAlphaComponent(0.22).cgColor
        stripes.strokeColor = UIColor(red:1,green:0.36,blue:0.27,alpha:0.95).cgColor
        stripes.lineWidth = 2
        stripes.fillColor = nil
        stripeClip.fillRule = .evenOdd
        stripes.mask = stripeClip
        fill.fillRule = .evenOdd
        mirror.fillColor = nil
        mirror.strokeColor = UIColor.systemPink.cgColor
        mirror.lineWidth = 2
        mirror.lineDashPattern = [6,4]
        dots.fillColor = UIColor.systemGreen.cgColor
        missing.fillColor = UIColor.systemGray.cgColor
        deviations.fillColor = UIColor.systemOrange.cgColor
        wire.fillColor = nil
        wire.strokeColor = UIColor.white.withAlphaComponent(0.32).cgColor
        wire.lineWidth = 0.5
        view.layer.addSublayer(wire)
        view.layer.addSublayer(markings)
        contrast.fillColor = nil
        contrast.strokeColor = UIColor.black.withAlphaComponent(0.85).cgColor
        contrast.lineJoin = .round
        for layer in [fill,stripes,keep,mirror,contrast,ink,estimated] { markings.addSublayer(layer) }
        for layer in [dots,missing,deviations] { view.layer.addSublayer(layer) }
        estimated.fillColor = nil
        estimated.strokeColor = mint.cgColor
        estimated.lineDashPattern = [5,5]
        estimated.lineWidth = 2.5
        estimated.lineJoin = .round
        view.layer.addSublayer(hair.backdrop)
        view.layer.addSublayer(hair.layer)
    }
    @Published var profile = ProfileStore.load()
    @Published var scanning = false
    @Published var scan = FaceScan()
    @Published var previewFit: PixelFit?
    @Published var denied = false
    var quality = Array(repeating:Quality(),count:Area.allCases.count)
    var liveNeck: V?
    var neckHistory = NeckHistory()
    var consumed = -1.0
    var lastSensorPose: TrackedPose?
    var scanMotion = ScanMotion()
    var scanContinuity = ScanContinuity()
    var anchor: UUID?
    var filter = Stabilizer()
    var correction = AxialCorrection()
    var jitter = [Float]()
    func hide() {
        contrast.path = nil
        zoomState = ShaveZoom()
        if zoomLocked { zoomLocked = false }
        if grid?.clear.isEmpty == false { grid?.clear = [] }
        if frozen { resumeLive() }
        if colorFound { colorFound = false }
        hair.layer.isHidden = true
        project = nil
        mapping = nil
        filter = Stabilizer()
        correction = AxialCorrection()
        jitter.removeAll()
        count = 0
        clock = 0
        scanMotion = ScanMotion()
        lastSensorPose = nil
        liveNeck = nil
        neckHistory = NeckHistory()
        stable = 0
        gate = GestureGate()
        fill.path = nil; mirror.path = nil; wire.path = nil
        keep.path = nil; stripes.isHidden = true; dots.path = nil
        missing.path = nil; deviations.path = nil
        view.transform = .identity
        estimated.isHidden = true
        ink.isHidden = true
    }
    func start() {
        if active && (timer != nil || requesting) { return }
        active = true
        guard ARFaceTrackingConfiguration.isSupported else { status = "Нужна камера TrueDepth"; return }
        requesting = true
        AVCaptureDevice.requestAccess(for: .video) { allowed in
            DispatchQueue.main.async {
                self.requesting = false
                guard self.active else { return }
                self.denied = !allowed
                guard allowed else { self.status = "Разрешите камеру в Настройках"; return }
                let configuration = ARFaceTrackingConfiguration()
                configuration.maximumNumberOfTrackedFaces = 1
                configuration.isLightEstimationEnabled = true
                let formats = ARFaceTrackingConfiguration.supportedVideoFormats.filter {
                    $0.captureDeviceType == .builtInTrueDepthCamera && $0.captureDevicePosition == .front
                }
                if let format = formats.max(by:{ $0.framesPerSecond < $1.framesPerSecond }) {
                    configuration.videoFormat = format
                }
                self.resetDepth()
                self.view.session.run(configuration)
                self.timer?.invalidate()
                self.timer = CADisplayLink(target: self, selector: #selector(self.drawFrame))
                self.timer?.add(to: .main, forMode: .common)
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
    }
    func stop() {
        finishTrace()
        active = false
        resetDepth()
        hide()
        timer?.invalidate()
        timer = nil
        view.session.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async { self.stop(); self.status = "Сбой камеры. Перезапустите её в настройках BeardLine" }
    }
    func sessionWasInterrupted(_ session: ARSession) {
        DispatchQueue.main.async { self.finishTrace(); self.hide(); self.resetDepth(); self.status = "Камера занята" }
    }
    func sessionInterruptionEnded(_ session: ARSession) {
        DispatchQueue.main.async {
            if self.active { self.stop(); self.start() }
        }
    }
    var surface: Surface? { didSet { hair.clear(); grid = nil } }
    var previous: Mask?
    var rings = [Ring]()
    var vertices = [V]()
    var viewer = V.zero
    var project: ((V)->CGPoint)?
    let estimated = CAShapeLayer()
    var neckDepth: Float = 0 { didSet { previous = nil; grid = nil } }
    var lastTime = -1.0
    var stable = 0
    @objc func drawFrame() {
        if frozen, let project {
            render(project)
            return
        }
        let current = view.session.currentFrame
        defer {
            if let trace, let current, view.bounds.width > 0, view.bounds.height > 0 {
                trace.submit(current,camera:self)
            }
        }
        guard let frame = current,
              CACurrentMediaTime()-frame.timestamp < DepthGate.maxAge,
              case .normal = frame.camera.trackingState,
              let face = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first, face.isTracked else {
            hide()
            resetDepth(keepScan:true)
            if scanning && !scan.samples.isEmpty &&
                !scanContinuity.observe(anchor:nil,time:CACurrentMediaTime(),valid:false) {
                scan = FaceScan()
            }
            let message = scanning ? "Откройте датчики и верните лицо в кадр" : "Лицо потеряно. Уберите триммер"
            if status != message { status = message }
            return
        }
        guard frame.timestamp != lastTime, view.bounds.width > 0 else { return }
        if face.identifier != anchor || frame.timestamp-lastTime > 0.16 || frame.timestamp < lastTime {
            hide()
            resetDepth(keepScan:true)
            anchor = face.identifier
        }
        lastTime = frame.timestamp
        vertices = face.geometry.vertices
        guard verifyDepth(frame:frame,face:face) else { return }
        stable += 1
        guard stable >= 5 else { return }
        let right = face.rightEyeTransform.columns.3
        let left = face.leftEyeTransform.columns.3
        let sign: Float = left.x > right.x ? 1 : -1
        let camera = frame.camera
        let relative = simd_inverse(camera.transform)*face.transform
        let t = relative.columns.3
        let raw = TrackedPose(position:V(t.x,t.y,t.z),rotation:simd_quatf(relative).vector,
                              mesh:vertices,time:lastTime)
        if scanning {
            collect(raw,face:face,frame:frame,local:simd_inverse(relative).columns.3,sign:sign)
            return
        }
        guard let profile, profile.vertices.count == vertices.count, profile.sign == sign else {
            self.profile = nil
            calibrate()
            return
        }
        inputs(face,lastTime)
        let pose = filter.update(raw)
        if let d = filter.innovation, d < 0.003 {
            jitter.append(d*d)
            if jitter.count > 30 { jitter.removeFirst() }
        } else { jitter.removeAll() }
        vertices = pose.mesh
        var model = simd_float4x4(simd_quatf(vector:pose.rotation))
        model.columns.3 = SIMD4(pose.position-V(0,0,correction.offset),1)
        let eye = simd_inverse(model).columns.3
        viewer = V(eye.x,eye.y,eye.z)
        if surface == nil {
            surface = Surface(vertices:profile.vertices,indices:face.geometry.triangleIndices.map(Int.init),
                              pupil:profile.pupil,rightSign:profile.sign)
            previous = nil
        }
        guard let surface else { return }
        let size = view.bounds.size
        let transform = camera.transform*model
        func screen(_ p: SIMD4<Float>) -> CGPoint {
            let v = transform * p
            return camera.projectPoint(V(v.x,v.y,v.z),orientation: .portrait, viewportSize: size)
        }
        if mapping == nil {
            mapping = PreviewMapping(anchorRightX:screen(right).x,anchorLeftX:screen(left).x,override:reverseOverlay)
        }
        guard let mapping else { return }
        let scale = view.window?.windowScene?.screen.nativeScale ?? view.traitCollection.displayScale
        if usesStencil && grid == nil { grid = ShaveGrid(surface,neck:neckDepth) }
        updateZoom(surface,size:size) { mapping.map(screen(SIMD4($0,1)),width:size.width) }
        let zoom: CGFloat = mode == .chin ? 1.7 : zoomState.scale
        let fit = previewFit ?? profile.fit
        let direction = reverseOverlay ? -sign : sign
        let neck = lastTime-depth.lastMap < 0.08 ? liveNeck : nil
        let projection: (V)->CGPoint = { vertex in
            let point = surface.adjusted(vertex,neck:neck)
            let p = mapping.map(screen(SIMD4(point,1)),width:size.width)
            return fit.apply(p,side:vertex.x*direction,scale:scale,zoom:zoom)
        }
        project = projection
        if previous != mask {
            rings = surface.rings(mask,neck:neckDepth)
            (field,lips) = surface.shavingArea(neckDepth:neckDepth)
            reflected = mask.symmetric ? [] : surface.rings(Mask(name:"",symmetric:false,zones:mask.zones.map(\.reflected)),neck:neckDepth)
            previous = mask
        }
        if !status.isEmpty { status = "" }
        if mode == .chin {
            let p = mapping.map(screen(SIMD4(surface.chin,1)),width:size.width)
            let dx = min(size.width*0.35,max(-size.width*0.35,(size.width/2-p.x)*1.7))
            let dy = min(size.height*0.35,max(-size.height*0.35,(size.height/2-p.y)*1.7))
            view.transform = CGAffineTransform(a:1.7,b:0,c:0,d:1.7,tx:dx,ty:dy)
        }
        if mode == .tryOn, let lux = frame.lightEstimate?.ambientIntensity {
            hair.ambient = 0.9*hair.ambient+0.1*min(1.35,max(0.55,sqrt(Double(lux)/1000)))
        }
        render(projection)
    }
}
struct CameraView: UIViewRepresentable {
    let camera: Camera
    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.clipsToBounds = true
        let view = camera.view
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([view.widthAnchor.constraint(equalTo:host.widthAnchor),
          view.heightAnchor.constraint(equalTo:host.heightAnchor),view.centerXAnchor.constraint(equalTo:host.centerXAnchor),
          view.centerYAnchor.constraint(equalTo:host.centerYAnchor)])
        return host
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
