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
    @objc func drawFrame() {
        guard let frame = view.session.currentFrame,
              case .normal = frame.camera.trackingState,
              let face = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first, face.isTracked else {
            ink.isHidden = true
            if status.isEmpty { status = "Лицо потеряно. Уберите триммер" }
            return
        }
        if !status.isEmpty { status = "" }
        ink.isHidden = false
        let path = UIBezierPath()
        for zone in mask.expanded {
            for (i, p) in zone.points.enumerated() {
                let angle = Float(p[0]) * 1.57
                let v = face.transform * SIMD4<Float>(-0.075*sin(angle), 0.025-Float(p[1])*0.115, 0.085*cos(angle), 1)
                let point = frame.camera.projectPoint(SIMD3(v.x,v.y,v.z), orientation: .portrait, viewportSize: view.bounds.size)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.close()
        }
        ink.path = path.cgPath
    }
}
struct CameraView: UIViewRepresentable {
    let camera: Camera
    func makeUIView(context: Context) -> ARSCNView { camera.view }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
