import SwiftUI
import ARKit
import AVFoundation

final class Camera: NSObject, ObservableObject, ARSCNViewDelegate {
    let view = ARSCNView(frame: .zero)
    @Published var status = "Ищу лицо"
    @Published var mask = Mask.basic
    var timer: CADisplayLink?
    var depth = DepthGate()
    var depthSamples = [Int]()
    var lastDepthLabel = -1.0
    @Published var depthReady = false
    @Published var depthLabel = "TrueDepth · поиск"
    @Published var depthDetails = ""
    let dots = CAShapeLayer()
    let ink = CAShapeLayer()
    let fill = CAShapeLayer(), mirror = CAShapeLayer(), wire = CAShapeLayer()
    @Published var mode = Mode.shave { didSet { if mode != .chin { view.transform = .identity } } }
    @Published var zone = 0
    @Published var gestures = false
    @Published var sensitivity: Float = 0.5
    @Published var debug = false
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
        wire.fillColor = nil
        wire.strokeColor = UIColor.white.withAlphaComponent(0.32).cgColor
        wire.lineWidth = 0.5
        for layer in [wire,fill,stripes,keep,mirror,ink,dots] { view.layer.addSublayer(layer) }
        estimated.fillColor = nil
        estimated.strokeColor = mint.cgColor
        estimated.lineDashPattern = [5,5]
        estimated.lineWidth = 2.5
        estimated.lineJoin = .round
        view.layer.addSublayer(estimated)
    }
    var requestCalibration = false
    func calibrate() {
        requestCalibration = true
        surface = nil
        stable = 0
        status = "Посмотрите прямо и расслабьте лицо"
        hide()
    }
    func hide() {
        stable = 0
        gate = GestureGate()
        fill.path = nil; mirror.path = nil; wire.path = nil
        keep.path = nil; stripes.isHidden = true; dots.path = nil
        view.transform = .identity
        estimated.isHidden = true
        ink.isHidden = true
    }
    func start() {
        if active && timer != nil { return }
        active = true
        guard ARFaceTrackingConfiguration.isSupported else { status = "Нужна камера TrueDepth"; return }
        AVCaptureDevice.requestAccess(for: .video) { allowed in
            DispatchQueue.main.async {
                guard self.active else { return }
                guard allowed else { self.status = "Разрешите камеру в Настройках"; return }
                let configuration = ARFaceTrackingConfiguration()
                configuration.maximumNumberOfTrackedFaces = 1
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
        active = false
        resetDepth()
        hide()
        timer?.invalidate()
        timer = nil
        view.session.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async { self.stop(); self.status = error.localizedDescription }
    }
    func sessionWasInterrupted(_ session: ARSession) {
        DispatchQueue.main.async { self.hide(); self.status = "Камера занята" }
    }
    func sessionInterruptionEnded(_ session: ARSession) {
        DispatchQueue.main.async {
            if self.active { self.stop(); self.start() }
        }
    }
    var surface: Surface?
    var previous: Mask?
    var rings = [Ring]()
    var vertices = [V]()
    var viewer = V.zero
    var project: ((V)->CGPoint)?
    let estimated = CAShapeLayer()
    var neckDepth: Float = 0 { didSet { previous = nil } }
    var lastTime = -1.0
    var stable = 0
    @objc func drawFrame() {
        guard let frame = view.session.currentFrame,
              CACurrentMediaTime()-frame.timestamp < 0.25,
              case .normal = frame.camera.trackingState,
              let face = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first, face.isTracked else {
            hide()
            resetDepth()
            if status != "Ищу лицо" && status != "Лицо потеряно. Уберите триммер" { status = "Лицо потеряно. Уберите триммер" }
            return
        }
        guard frame.timestamp != lastTime, view.bounds.width > 0 else { return }
        lastTime = frame.timestamp
        vertices = face.geometry.vertices
        guard verifyDepth(frame:frame,face:face) else { return }
        stable += 1
        guard stable >= 5 else { return }
        inputs(face,frame.timestamp)
        let right = face.rightEyeTransform.columns.3
        let left = face.leftEyeTransform.columns.3
        let localCamera = simd_inverse(face.transform) * frame.camera.transform.columns.3
        viewer = V(localCamera.x,localCamera.y,localCamera.z)
        if surface?.neutral.count != vertices.count { surface = nil }
        if surface == nil {
            guard abs(localCamera.x) < abs(localCamera.z)*0.27,abs(localCamera.y) < abs(localCamera.z)*0.35 else {
                status = "Держите телефон на уровне глаз и смотрите прямо"
                return
            }
            guard (face.blendShapes[.jawOpen]?.floatValue ?? 0) < 0.12 else {
                status = "Закройте рот для калибровки"
                return
            }
            let url = Library.folder.appending(path:"neutral.json")
            let sign: Float = left.x > right.x ? 1 : -1
            mapping = nil
            var neutral = Neutral(vertices:vertices,pupil:V(0,(right.y+left.y)/2,(right.z+left.z)/2),sign:sign)
            if !requestCalibration,let data = try? Data(contentsOf:url),
               let saved = try? JSONDecoder().decode(Neutral.self,from:data),
               saved.vertices.count == vertices.count,saved.sign == sign {
                neutral = saved
            } else {
                do { try JSONEncoder().encode(neutral).write(to:url,options:[.atomic,.completeFileProtection]) }
                catch { photoError = "Не удалось сохранить калибровку. " + error.localizedDescription }
            }
            requestCalibration = false
            surface = Surface(vertices:neutral.vertices,indices:face.geometry.triangleIndices.map(Int.init),
                              pupil:neutral.pupil,rightSign:neutral.sign)
            previous = nil
        }
        guard let surface else { return }
        let size = view.bounds.size
        let transform = face.transform
        let camera = frame.camera
        func screen(_ p: SIMD4<Float>) -> CGPoint {
            let v = transform * p
            return camera.projectPoint(V(v.x,v.y,v.z),orientation: .portrait, viewportSize: size)
        }
        if mapping == nil {
            mapping = PreviewMapping(anchorRightX:screen(right).x,anchorLeftX:screen(left).x,override:reverseOverlay)
        }
        guard let mapping else { return }
        let projection: (V)->CGPoint = { mapping.map(screen(SIMD4($0,1)),width:size.width) }
        project = projection
        if previous != mask {
            rings = surface.rings(mask,neck:neckDepth)
            (field,lips) = surface.shavingArea(neckDepth:neckDepth)
            reflected = mask.symmetric ? [] : surface.rings(Mask(name:"",symmetric:false,zones:mask.zones.map(\.reflected)),neck:neckDepth)
            previous = mask
        }
        if !status.isEmpty { status = "" }
        if mode == .chin {
            let p = projection(surface.chin)
            let dx = min(size.width*0.35,max(-size.width*0.35,(size.width/2-p.x)*1.7))
            let dy = min(size.height*0.35,max(-size.height*0.35,(size.height/2-p.y)*1.7))
            view.transform = CGAffineTransform(a:1.7,b:0,c:0,d:1.7,tx:dx,ty:dy)
        }
        render(projection)
    }
}
private struct Neutral: Codable {
    let vertices: [V]
    let pupil: V
    let sign: Float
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
