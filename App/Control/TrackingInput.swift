import ARKit
extension Camera {
    func inputs(_ face: ARFaceAnchor,_ time: Double) {
        if debug {
            count += 1
            if time-clock >= 1 {
                fps = Int(Double(count)/(time-clock))
                clock = time
                count = 0
            }
        }
        guard gestures,!editing else { gate = GestureGate(); return }
        let b = face.blendShapes
        let blink = min(b[.eyeBlinkLeft]?.floatValue ?? 0,b[.eyeBlinkRight]?.floatValue ?? 0)
        if let cmd = gate.update(blink:blink,brow:b[.browInnerUp]?.floatValue ?? 0,sensitivity:sensitivity,time:time) {
            act(cmd,handsFree:true)
        }
    }
}
