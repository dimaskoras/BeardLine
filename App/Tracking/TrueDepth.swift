import ARKit
import AVFoundation
import CoreVideo
import UIKit

extension Camera {
    func resetDepth() {
        depth = DepthGate()
        depthSamples.removeAll(keepingCapacity:true)
        lastDepthLabel = -1
        if depthReady || depthLabel != "TrueDepth · поиск" {
            depthReady = false
            depthLabel = "TrueDepth · поиск"
            depthDetails = ""
        }
    }

    // Sample in native sensor coordinates. Display mirroring and chin zoom
    // must never be applied when indexing a raw depth map.
    func readDepth(frame: ARFrame,face: ARFaceAnchor) {
        guard let data = frame.capturedDepthData else { return }
        let stamp = frame.capturedDepthDataTimestamp
        guard stamp > depth.lastMap else { return }
        let metric = data.depthDataType == kCVPixelFormatType_DepthFloat32
            ? data : data.converting(toDepthDataType:kCVPixelFormatType_DepthFloat32)
        let map = metric.depthDataMap
        guard CVPixelBufferLockBaseAddress(map,.readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return }
        let width = CVPixelBufferGetWidth(map), height = CVPixelBufferGetHeight(map)
        let row = CVPixelBufferGetBytesPerRow(map)/MemoryLayout<Float>.stride
        let buffer = base.assumingMemoryBound(to:Float.self)
        let k = frame.camera.intrinsics
        let resolution = frame.camera.imageResolution
        let sx = Float(width)/Float(resolution.width), sy = Float(height)/Float(resolution.height)
        let transform = simd_inverse(frame.camera.transform)*face.transform
        var accepted = [Float]()
        var tested = 0
        var samples = [Int]()
        for i in stride(from:0,to:vertices.count,by:5) {
            let v = vertices[i]
            if v.y > 0.035 || abs(v.x) > 0.075 { continue }
            let p = transform * SIMD4<Float>(v,1)
            let z = -p.z
            guard z > 0.1 else { continue }
            let x = (k.columns.0.x*p.x/z+k.columns.2.x)*sx
            let y = (k.columns.2.y-k.columns.1.y*p.y/z)*sy
            guard x >= 0, x < Float(width), y >= 0, y < Float(height) else { continue }
            tested += 1
            let value = buffer[Int(y)*row+Int(x)]
            if DepthGate.agrees(value,expected:z) {
                accepted.append(value)
                samples.append(i)
            }
        }
        depth.record(timestamp:stamp,now:frame.timestamp,accepted:accepted,total:tested)
        depthSamples = samples
    }

    func verifyDepth(frame: ARFrame,face: ARFaceAnchor) -> Bool {
        readDepth(frame:frame,face:face)
        let time = frame.timestamp
        let good = depth.valid(at:time)
        if good != depthReady || time-lastDepthLabel > 0.3 {
            lastDepthLabel = time
            depthReady = good
            depthLabel = good ? "TrueDepth · \(Int((depth.distance*100).rounded())) см" : "TrueDepth · нет глубины"
            let age = depth.lastMap.isFinite ? Int(max(0,time-depth.lastMap)*1000) : 0
            depthDetails = "\(depth.matches)/\(depth.count) точек · \(age) мс"
        }
        guard good else {
            hide()
            let note = time-depth.lastMap > DepthGate.maxAge
                ? "Нет карты глубины. Откройте датчики TrueDepth"
                : "Проверяю глубину. Держите лицо в кадре"
            if status != note { status = note }
            return false
        }
        return true
    }
}
