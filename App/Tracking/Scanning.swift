import ARKit
import UIKit

extension Camera {
    func calibrate() {
        hide()
        resetDepth()
        scanning = true
        scan = FaceScan()
        surface = nil
        status = "Смотрите прямо и расслабьте лицо"
        start()
    }
    func cancelScan() {
        guard profile != nil else { return }
        scan = FaceScan()
        scanning = false
        hide()
        resetDepth()
    }
    func deleteProfile() {
        do {
            try ProfileStore.delete()
            stop()
            profile = nil
            surface = nil
            vertices = []
            scan = FaceScan()
            scanning = false
            status = "Ищу лицо"
        } catch { photoError = "Не удалось удалить профиль. Разблокируйте iPhone и повторите." }
    }
    func saveFit(_ fit: PixelFit) {
        guard var p = profile, p.fit != fit else { return }
        p.fit = fit
        do { try ProfileStore.save(p); profile = p }
        catch { photoError = "Подгонка не сохранена. Проверьте свободное место." }
    }
    func collect(_ pose: TrackedPose, face: ARFaceAnchor, frame: ARFrame, local: SIMD4<Float>, sign: Float) {
        guard !editing, photoError.isEmpty, scan.result == nil else { return }
        if debug {
            let size = view.bounds.size
            let points = pose.mesh.map { v -> CGPoint in
                let world = face.transform * SIMD4<Float>(v,1)
                return frame.camera.projectPoint(V(world.x,world.y,world.z),orientation:.portrait,viewportSize:size)
            }
            let ids = face.geometry.triangleIndices
            let path = CGMutablePath()
            for i in stride(from:0,to:ids.count,by:3) {
                path.move(to:points[Int(ids[i])])
                path.addLine(to:points[Int(ids[i+1])])
                path.addLine(to:points[Int(ids[i+2])])
            }
            wire.path = path
        } else { wire.path = nil }
        let steady = scanMotion.update(pose)
        let fresh = depth.lastMap > consumed && abs(pose.time-depth.lastMap) <= 0.05
        consumed = depth.lastMap
        guard (0.25...0.65).contains(length3(pose.position)) else {
            status = "Держите iPhone в 25–65 см от лица"
            return
        }
        let vertical = (frame.camera.viewMatrix(for:.portrait)*face.transform).columns.1
        let angles = V(atan2(local.x*sign,local.z),atan2(local.y,local.z),atan2(vertical.x,vertical.y))
        if let message = scan.guidance(angles) {
            if status != message { status = message }
            return
        }
        let weights = face.blendShapes
        func value(_ key: ARFaceAnchor.BlendShapeLocation) -> Float { weights[key]?.floatValue ?? 0 }
        let expression = ScanExpression(jaw:value(.jawOpen),
            smile:max(value(.mouthSmileLeft),value(.mouthSmileRight)),
            pucker:value(.mouthPucker),puff:value(.cheekPuff),
            sideways:max(value(.jawLeft),value(.jawRight)))
        if let message = expression.hint {
            if status != message { status = message }
            return
        }
        guard steady else {
            if status != "Задержитесь в этом положении" { status = "Задержитесь в этом положении" }
            return
        }
        guard fresh else { return }
        let eyes = (face.leftEyeTransform.columns.3+face.rightEyeTransform.columns.3)*0.5
        let m = ScanMeasurement(pose:pose,pupil:V(0,eyes.y,eyes.z),sign:sign,regions:quality,neck:liveNeck)
        let previous = scan.angle
        let note = scan.accept(m,angles:angles)
        let message = note ?? (previous == scan.angle ? "Ракурс подходит. Не двигайтесь" : scan.hint)
        if status != message { status = message }
        if let result = scan.result {
            do {
                try ProfileStore.save(result)
                profile = result
                cancelScan()
            } catch {
                scan.retry()
                photoError = "Профиль не сохранён. Проверьте место на iPhone и повторите проверку."
            }
        }
    }
}
