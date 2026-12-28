import SwiftUI
import ARKit
import AVFoundation

final class Camera: NSObject, ObservableObject, ARSessionDelegate {
    let view = ARSCNView(frame: .zero)
    @Published var status = "Ищу лицо"
    @Published var mask = Mask.basic
    var timer: CADisplayLink?
    let ink = CAShapeLayer()
    var active = false
    override init() {
        super.init()
        view.session.delegate = self
        ink.fillColor = nil
        ink.strokeColor = UIColor.systemMint.cgColor
        ink.lineWidth = 3
        view.layer.addSublayer(ink)
        estimated.fillColor = nil
        estimated.strokeColor = UIColor.systemYellow.cgColor
        estimated.lineDashPattern = [5,5]
        estimated.lineWidth = 3
        view.layer.addSublayer(estimated)
    }
    func start() {
        active = true
        guard ARFaceTrackingConfiguration.isSupported else { status = "Нужна камера TrueDepth"; return }
        AVCaptureDevice.requestAccess(for: .video) { allowed in
            DispatchQueue.main.async {
                guard self.active else { return }
                guard allowed else { self.status = "Разрешите камеру в Настройках"; return }
                self.view.session.run(ARFaceTrackingConfiguration())
                self.timer?.invalidate()
                self.timer = CADisplayLink(target: self, selector: #selector(self.drawFrame))
                self.timer?.add(to: .main, forMode: .common)
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
    }
    func stop() {
        active = false
        timer?.invalidate()
        view.session.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async { self.stop(); self.status = error.localizedDescription }
    }
    var surface: Surface?
    var previous: Mask?
    var segments = [Segment]()
    var vertices = [V]()
    var project: ((V)->CGPoint)?
    let estimated = CAShapeLayer()
    var neckDepth: Float = 0 { didSet { previous = nil } }
    var lastTime = -1.0
    var stable = 0
    @objc func drawFrame() {
        guard let frame = view.session.currentFrame,
              case .normal = frame.camera.trackingState,
              let face = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first, face.isTracked else {
            stable = 0
            estimated.isHidden = true
            ink.isHidden = true
            if status.isEmpty { status = "Лицо потеряно. Уберите триммер" }
            return
        }
        guard frame.timestamp != lastTime, view.bounds.width > 0 else { return }
        lastTime = frame.timestamp
        stable += 1
        guard stable >= 5 else { return }
        vertices = face.geometry.vertices
        let right = face.rightEyeTransform.columns.3
        let left = face.leftEyeTransform.columns.3
        if surface == nil {
            guard (face.blendShapes[.jawOpen]?.floatValue ?? 0) < 0.12 else {
                status = "Закройте рот для калибровки"
                return
            }
            surface = Surface(vertices: vertices, indices: face.geometry.triangleIndices.map(Int.init),
                              pupil: V(0,(right.y+left.y)/2,(right.z+left.z)/2), rightSign: right.x > left.x ? 1 : -1)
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
        let flip = screen(right).x < screen(left).x
        let projection: (V)->CGPoint = { point in
            let p = screen(SIMD4(point,1))
            return flip ? CGPoint(x:size.width-p.x,y:p.y) : p
        }
        project = projection
        if previous != mask {
            segments = surface.lines(mask,neck: neckDepth)
            previous = mask
        }
        if !status.isEmpty { status = "" }
        render(projection)
    }
}
struct CameraView: UIViewRepresentable {
    let camera: Camera
    func makeUIView(context: Context) -> ARSCNView { camera.view }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
