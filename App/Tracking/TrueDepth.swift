import ARKit
import AVFoundation
import CoreVideo
import UIKit

extension Camera {
    func resetDepth(keepScan: Bool = false) {
        if !keepScan || !scanning {
            if scanning && !scan.samples.isEmpty { scan = FaceScan() }
            scanContinuity = ScanContinuity()
            consumed = -1
        }
        anchor = nil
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
        guard stamp <= frame.timestamp+0.025, frame.timestamp-stamp <= 0.05 else { return }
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
        let image = frame.capturedImage
        guard CVPixelBufferGetWidth(image) == Int(resolution.width),
              CVPixelBufferGetHeight(image) == Int(resolution.height),
              abs(sx/sy-1) < 0.02, k.columns.0.x > 0, k.columns.1.y > 0 else { return }
        if let calibration = metric.cameraCalibrationData {
            let ref = calibration.intrinsicMatrixReferenceDimensions
            let dk = calibration.intrinsicMatrix
            guard ref.width > 0, ref.height > 0,
                  abs(dk.columns.0.x/Float(ref.width)-k.columns.0.x/Float(resolution.width)) < 0.08,
                  abs(dk.columns.1.y/Float(ref.height)-k.columns.1.y/Float(resolution.height)) < 0.08,
                  abs(dk.columns.2.x/Float(ref.width)-k.columns.2.x/Float(resolution.width)) < 0.04,
                  abs(dk.columns.2.y/Float(ref.height)-k.columns.2.y/Float(resolution.height)) < 0.04 else { return }
        }
        guard let chin = vertices.min(by:{ $0.y < $1.y }) else { return }
        let sign: Float = face.leftEyeTransform.columns.3.x > face.rightEyeTransform.columns.3.x ? 1 : -1
        var regions = Array(repeating:Quality(),count:Area.allCases.count)
        var residuals = [Float]()
        var accepted = [Float]()
        var tested = 0
        var samples = [Int]()
        missingIDs.removeAll(keepingCapacity:true)
        deviationIDs.removeAll(keepingCapacity:true)
        obstructed.removeAll(keepingCapacity:true)
        for i in vertices.indices {
            let sample = i%5 == 0
            if !sample && mode != .tryOn { continue }
            let v = vertices[i]
            if v.y > 0.035 || abs(v.x) > 0.075 { continue }
            let p = transform * SIMD4<Float>(v,1)
            let z = -p.z
            guard z > 0.1 else { obstructed.insert(i); continue }
            let x = (k.columns.0.x*p.x/z+k.columns.2.x)*sx
            let y = (k.columns.2.y-k.columns.1.y*p.y/z)*sy
            guard x >= 0, x < Float(width), y >= 0, y < Float(height) else { obstructed.insert(i); continue }
            let value = buffer[Int(y)*row+Int(x)]
            let area = Area.at(v,sign:sign,bottom:chin.y)
            let valid = value.isFinite && value > 0.12 && value < 1.2
            if !valid || value < z-0.007 || value > z+0.018 { obstructed.insert(i) }
            guard sample else { continue }
            tested += 1
            regions[area.rawValue].record(valid ? value-z : nil)
            if !valid { missingIDs.append(i) }
            else if abs(value-z) > 0.012 { deviationIDs.append(i) }
            else { samples.append(i) }
            if valid && abs(v.x) < 0.033 && v.y > -0.02 && v.y < 0.025 {
                if abs(value-z) < 0.008 { residuals.append(value-z) }
            }
            if DepthGate.agrees(value,expected:z) {
                accepted.append(value)
            }
        }
        depth.record(timestamp:stamp,now:frame.timestamp,accepted:accepted,total:tested)
        depthSamples = samples
        let steady = lastSensorPose.map { pose in
            let t = transform.columns.3
            let now = TrackedPose(position:V(t.x,t.y,t.z),rotation:simd_quatf(transform).vector,mesh:[],time:stamp)
            return now.movement(from:pose) < 0.002 && stamp-pose.time < 0.1
        } ?? false
        let t = transform.columns.3
        lastSensorPose = TrackedPose(position:V(t.x,t.y,t.z),rotation:simd_quatf(transform).vector,mesh:[],time:stamp)
        // Freeze the learned offset while a foreground object covers reference points.
        if !usesStencil || (deviationIDs.count+missingIDs.count)*10 < tested {
            correction.measure(steady && depth.valid(at:frame.timestamp) ? residuals : [])
        }
        var probes = [V]()
        // Compare local chroma to the chin in the same bi-planar camera image.
        if CVPixelBufferGetPlaneCount(image) == 2,
           CVPixelBufferLockBaseAddress(image,.readOnly) == kCVReturnSuccess {
            defer { CVPixelBufferUnlockBaseAddress(image,.readOnly) }
            let inverse = simd_inverse(transform)
            func probe(_ v: V) -> (V,UV)? {
                let p = transform*SIMD4(v,1)
                guard -p.z > 0.1 else { return nil }
                let x = k.columns.2.x-k.columns.0.x*p.x/p.z
                let y = k.columns.2.y+k.columns.1.y*p.y/p.z
                guard x >= 0, y >= 0, x*sx < Float(width), y*sy < Float(height),
                      Int(x)/2 < CVPixelBufferGetWidthOfPlane(image,1),
                      Int(y)/2 < CVPixelBufferGetHeightOfPlane(image,1),
                      let plane = CVPixelBufferGetBaseAddressOfPlane(image,1) else { return nil }
                let index = Int(y)/2*CVPixelBufferGetBytesPerRowOfPlane(image,1)+Int(x)/2*2
                let bytes = plane.assumingMemoryBound(to:UInt8.self)
                let d = buffer[Int(y*sy)*row+Int(x*sx)]
                guard d.isFinite, d > 0.12, d < 1 else { return nil }
                let local = inverse*SIMD4(-p.x*d/p.z,-p.y*d/p.z,-d,1)
                return (V(local.x,local.y,local.z),UV(Float(bytes[index]),Float(bytes[index+1])))
            }
            if mode == .tryOn, !scanning, let source = fitting.selected.hair.source,
               stamp >= nextSample, depth.valid(at:frame.timestamp), let surface, surface.uv.count == vertices.count {
                nextSample = stamp+0.4
                let format = CVPixelBufferGetPixelFormatType(image)
                let video = format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                if (video || format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange),
                   let plane = CVPixelBufferGetBaseAddressOfPlane(image,0) {
                    let bytes = plane.assumingMemoryBound(to:UInt8.self)
                    let strideY = CVPixelBufferGetBytesPerRowOfPlane(image,0)
                    func sample(_ v: V, tolerance: Float) -> HairColor? {
                        guard let (local,c) = probe(v), length3(local-v) < tolerance else { return nil }
                        let p = transform*SIMD4(v,1)
                        let x = Int(k.columns.2.x-k.columns.0.x*p.x/p.z)
                        let y = Int(k.columns.2.y+k.columns.1.y*p.y/p.z)
                        guard x >= 0, y >= 0, x < CVPixelBufferGetWidthOfPlane(image,0),
                              y < CVPixelBufferGetHeightOfPlane(image,0) else { return nil }
                        return HairColor.pixel(y:bytes[y*strideY+x],cb:UInt8(c.x),cr:UInt8(c.y),video:video)
                    }
                    var hairs = [HairColor](), skin = [HairColor]()
                    for i in vertices.indices {
                        let uv = surface.uv[i], x = abs(uv.x)
                        let cheek = x > 0.21 && x < 0.44 && uv.y > 0.16 && uv.y < 0.31
                        let jaw = uv.y > 0.75 && uv.y < 0.98 && x < 0.38
                        let side = x > 0.31 && x < 0.59 && uv.y > 0.51 && uv.y < 0.74
                        if cheek, let color = sample(vertices[i],tolerance:0.011) { skin.append(color) }
                        if source == .beard && (jaw || side),
                           let color = sample(vertices[i],tolerance:0.016) { hairs.append(color) }
                    }
                    if source == .head {
                        // Above the forehead, retain only readings close to the estimated scalp.
                        for j in 0...8 {
                            let up = Float(j)*0.035+0.64
                            for i in -10...10 {
                                let angle = Float(i)*0.066
                                let r = surface.radius*(1.15-(up-0.64)*0.95)
                                let point = V(r*sin(angle),surface.eye+up*surface.height,surface.axis+r*cos(angle))
                                if let color = sample(point,tolerance:0.036) { hairs.append(color) }
                            }
                        }
                    }
                    let color = HairColor.estimate(samples:hairs,skin:skin)
                    if let color {
                        let value = color.smoothed(from:sampledColor)
                        if sampledColor != value { sampledColor = value }
                    }
                    if colorFound != (color != nil) { colorFound = color != nil }
                } else if colorFound { colorFound = false }
            }
            if let (_,color) = probe(chin+V(0,0.008,0)) {
                for x in -1...1 {
                    for y in 1...3 {
                        let target = chin+V(Float(x)*0.012,-0.009*Float(y),-0.022)
                        guard let (p,c) = probe(target), ((c-color)*(c-color)).sum() < 196,
                              length3(p-target) < 0.04 else { continue }
                        probes.append(p)
                    }
                }
            }
        }
        liveNeck = neckHistory.update(probes,chin:chin)
        if !scanning, let baseline = profile?.neck, let current = liveNeck,
           length3(current-baseline) > 0.035 {
            liveNeck = nil
        }
        for i in 0..<9 {
            var diff: Float?
            if let liveNeck, probes.indices.contains(i) { diff = probes[i].z-liveNeck.z }
            regions[Area.neck.rawValue].record(diff)
        }
        if usesStencil, !scanning, grid != nil, let surface {
            grid?.measure(vertices:vertices,time:stamp) { v in
                let expected = surface.adjusted(v,neck:liveNeck)
                let point = transform * SIMD4<Float>(expected,1)
                let z = -point.z
                guard z > 0.1 else { return nil }
                let x = Int((k.columns.0.x*point.x/z+k.columns.2.x)*sx)
                let y = Int((k.columns.2.y-k.columns.1.y*point.y/z)*sy)
                guard x > 0, x < width-1, y > 0, y < height-1 else { return nil }
                let i = y*row+x
                return DepthStencil.residual([buffer[i],buffer[i-1],buffer[i+1],buffer[i-row],buffer[i+row]],expected:z)
            }
        }
        quality = regions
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
            let ageText = depth.lastMap.isFinite ? "\(age) мс" : "нет карты"
            let delay = Int(max(0,CACurrentMediaTime()-time)*1000)
            let noise = jitter.isEmpty ? "нет данных" : String(format:"%.2f мм",sqrt(jitter.reduce(0,+)/Float(jitter.count))*1000)
            depthDetails = "\(depth.matches)/\(depth.count) точек · глубина \(ageText) · кадр \(delay) мс · дрожание \(noise)"
        }
        if scanning {
            let resume = scanContinuity.observe(anchor:face.identifier,time:time,valid:good)
            if !resume && !scan.samples.isEmpty {
                scan = FaceScan()
                consumed = -1
            }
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
