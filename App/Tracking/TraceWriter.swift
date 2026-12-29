import ARKit
import AVFoundation
import UIKit

private func matrix(_ m: simd_float4x4) -> [Float] {
    (0..<4).flatMap { c in (0..<4).map { r in m[c][r] } }
}
private func intrinsics(_ m: simd_float3x3) -> [Float] {
    (0..<3).flatMap { c in (0..<3).map { r in m[c][r] } }
}
private func affine(_ t: CGAffineTransform) -> [CGFloat] {
    [t.a,t.b,t.c,t.d,t.tx,t.ty]
}

// Construct on the display thread. The writer never consults mutable camera state.
struct TraceFrame {
    let image: CVPixelBuffer
    let depth: AVDepthData?
    let depthTime: Double
    let time: Int64
    let mesh: Data
    let triangles: [Int16]
    var fields: [String:Any]

    init(_ frame: ARFrame, time: Int64, camera: Camera) {
        image = frame.capturedImage
        depth = frame.capturedDepthData
        depthTime = frame.capturedDepthDataTimestamp
        self.time = time
        let ar = frame.camera
        let size = camera.view.bounds.size
        let display = frame.displayTransform(for:.portrait,viewportSize:size)
        var row: [String:Any] = [
            "pts_us":time, "timestamp":frame.timestamp, "K":intrinsics(ar.intrinsics),
            "image":[CVPixelBufferGetWidth(image),CVPixelBufferGetHeight(image)],
            "viewport":[size.width,size.height], "display":affine(display),
            "zoom":affine(camera.view.transform), "mirrorOverride":camera.reverseOverlay,
            "scale":camera.view.window?.windowScene?.screen.nativeScale ?? camera.view.traitCollection.displayScale,
            "mode":camera.mode.rawValue, "status":camera.status, "guide":camera.guide,
            "scanning":camera.scanning, "samples":camera.scan.samples.count,
            "gate":camera.depthReady, "matched":camera.depth.matches, "tested":camera.depth.count,
            "offset_m":camera.correction.offset, "neck_m":camera.neckDepth, "step":camera.stepIndex,
            "meshCount":0, "projected":false
        ]
        if camera.depth.lastMap.isFinite { row["gateTimestamp"] = camera.depth.lastMap }
        if let fit = camera.previewFit ?? camera.profile?.fit {
            row["fit"] = [fit.common,fit.left,fit.right].map { [$0.x,$0.y] }
        }
        if let face = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first, face.isTracked {
            let raw = face.geometry.vertices
            triangles = face.geometry.triangleIndices
            row["meshCount"] = raw.count
            row["faceToCamera"] = matrix(simd_inverse(ar.transform)*face.transform)
            row["expression"] = Dictionary(uniqueKeysWithValues:face.blendShapes.map { ($0.key.rawValue,$0.value) })
            row["eyes"] = [matrix(face.leftEyeTransform),matrix(face.rightEyeTransform)]
            var screen = [CGPoint]()
            if camera.lastTime == frame.timestamp, !camera.scanning, camera.stable >= 5,
               camera.vertices.count == raw.count, let project = camera.project {
                screen = camera.vertices.map(project)
                row["projected"] = true
                row["flip"] = camera.mapping?.flip
                row["contour"] = camera.rings.map { ring in
                    ring.samples.map { sample -> [CGFloat] in
                        let p = project(sample.sample(camera.vertices))
                        return [p.x,p.y]
                    }
                }
            }
            mesh = TraceData.mesh(raw,screen:screen)
        } else {
            mesh = Data()
            triangles = []
        }
        fields = row
    }
}

// One session, one serial queue. Backpressure drops the entire sample, never
// a video frame independently of its associated geometry.
final class TraceWriter {
    let folder: URL
    private let queue = DispatchQueue(label:"BeardLine.diagnostic",qos:.userInitiated)
    private let slots = DispatchSemaphore(value:2)
    private var video: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var pixels: AVAssetWriterInputPixelBufferAdaptor?
    private var log: FileHandle?
    private var depths: FileHandle?
    private var meshes: FileHandle?
    private var depthTime = -Double.infinity
    private var topology = false
    private var written = 0, rejected = 0, maps = 0
    private var events = ["мкс\tрежим\tглубина\tточки\tвершины\tсообщение"]
    private var failure: Error?
    private var skipped = 0
    private var clock = TraceClock()

    init(folder: URL) { self.folder = folder }

    func submit(_ frame: ARFrame, camera: Camera) {
        guard let time = clock.sample(frame.timestamp) else { return }
        guard slots.wait(timeout:.now()) == .success else { skipped += 1; return }
        let packet = TraceFrame(frame,time:time,camera:camera)
        queue.async {
            defer { self.slots.signal() }
            guard self.failure == nil else { return }
            do { try self.append(packet) } catch { self.failure = error }
        }
    }

    private func open(_ image: CVPixelBuffer) throws {
        func file(_ name: String) throws -> FileHandle {
            let url = folder.appending(path:name)
            try Data().write(to:url,options:.completeFileProtection)
            return try FileHandle(forWritingTo:url)
        }
        log = try file("frames.jsonl")
        depths = try file("depth.f32")
        meshes = try file("mesh.f32")
        let writer = try AVAssetWriter(outputURL:folder.appending(path:"camera.mp4"),fileType:.mp4)
        let settings: [String:Any] = [
            AVVideoCodecKey:AVVideoCodecType.h264,
            AVVideoWidthKey:CVPixelBufferGetWidth(image), AVVideoHeightKey:CVPixelBufferGetHeight(image),
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:6_000_000,AVVideoAllowFrameReorderingKey:false]
        ]
        let stream = AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        stream.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:stream,sourcePixelBufferAttributes:nil)
        guard writer.canAdd(stream) else { throw Problem("Кодек записи недоступен") }
        writer.add(stream)
        guard writer.startWriting() else { throw Problem("Не удалось начать запись видео") }
        writer.startSession(atSourceTime:.zero)
        video = writer
        input = stream
        pixels = adaptor
    }

    private func append(_ packet: TraceFrame) throws {
        if video == nil { try open(packet.image) }
        guard let video, video.status == .writing, let input, let pixels,
              let meshes, let depths, let log else { throw Problem("Запись прервана") }
        guard input.isReadyForMoreMediaData else { rejected += 1; return }
        let pts = CMTime(value:packet.time,timescale:1_000_000)
        guard pixels.append(packet.image,withPresentationTime:pts) else { throw Problem("Ошибка записи видео") }
        var row = packet.fields
        row["frame"] = written
        if !packet.triangles.isEmpty && !topology {
            try JSONEncoder().encode(packet.triangles).write(to:folder.appending(path:"triangles.json"))
            topology = true
        }
        row["meshOffset"] = try meshes.offset()
        try meshes.write(contentsOf:packet.mesh)
        if let data = packet.depth, packet.depthTime.isFinite, packet.depthTime > 0 {
            row["depthTimestamp"] = packet.depthTime
            if packet.depthTime > depthTime {
                let metric = data.depthDataType == kCVPixelFormatType_DepthFloat32
                    ? data : data.converting(toDepthDataType:kCVPixelFormatType_DepthFloat32)
                let buffer = metric.depthDataMap
                if CVPixelBufferLockBaseAddress(buffer,.readOnly) == kCVReturnSuccess {
                    defer { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) }
                    if let base = CVPixelBufferGetBaseAddress(buffer) {
                        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
                        row["depthOffset"] = try depths.offset()
                        row["depthSize"] = [w,h]
                        row["filtered"] = metric.isDepthDataFiltered
                        if let cal = metric.cameraCalibrationData {
                            row["depthK"] = intrinsics(cal.intrinsicMatrix)
                            let ref = cal.intrinsicMatrixReferenceDimensions
                            row["depthReference"] = [ref.width,ref.height]
                        }
                        try depths.write(contentsOf:TraceData.depth(base,width:w,height:h,stride:CVPixelBufferGetBytesPerRow(buffer)))
                        depthTime = packet.depthTime
                        maps += 1
                    }
                }
            }
        }
        var line = try JSONSerialization.data(withJSONObject:row)
        line.append(10)
        try log.write(contentsOf:line)
        let note = (row["status"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (row["guide"] as? String ?? "")
        let state = row["gate"] as? Bool == true ? "да" : "нет"
        let counts = "\(row["matched"] ?? 0)/\(row["tested"] ?? 0)"
        events.append(["\(packet.time)",row["mode"] as? String ?? "",state,counts,"\(row["meshCount"] ?? 0)",note].joined(separator:"\t"))
        written += 1
    }

    struct Output {
        let url: URL
        let summary: String
        let incomplete: Bool
    }

    func finish(_ done: @escaping (Result<Output,Error>)->Void) {
        let dropped = skipped
        queue.async {
            do {
                try self.log?.close()
                try self.meshes?.close()
                try self.depths?.close()
                if let failure = self.failure { throw failure }
                guard let video = self.video, self.written > 0 else { throw Problem("Нет кадров. Дождитесь камеры и повторите запись.") }
                self.input?.markAsFinished()
                video.finishWriting {
                    self.queue.async {
                        do {
                            guard video.status == .completed else { throw Problem("Видео не сохранено. Проверьте свободное место.") }
                            let url = try self.archive(dropped:dropped)
                            done(.success(url))
                        } catch { done(.failure(error)) }
                    }
                }
            } catch {
                self.video?.cancelWriting()
                done(.failure(error))
            }
        }
    }

    private func archive(dropped: Int) throws -> Output {
        let notes = """
        BeardLine diagnostics v1. Video frames: \(written). Unique depth maps: \(maps). Dropped: \(dropped+rejected).
        camera.mp4: raw camera axes, no audio, no overlay. frames.jsonl: one row per encoded frame in order.
        pts_us = video presentation time in microseconds. timestamp and depthTimestamp = AR seconds on the same clock.
        All binary offsets are bytes. Float32 little endian. Invalid/missing values may be NaN.
        mesh.f32: meshCount records of [x,y,z,screenX,screenY] per frame at meshOffset.
        XYZ = raw face-local metres. triangles.json = zero-based indices in triples if tracked.
        screenXY = stabilised, fitted preview points before zoom, NaN when unavailable.
        contour = projected mask rings before visibility clipping, in the same points.
        K, depthK and faceToCamera are column-major. Camera looks along -Z. Image pixel Y points down.
        display = normalised camera to portrait viewport. Affine order [a,b,c,d,tx,ty].
        Apply zoom around viewport centre to preview and screenXY. fit = common,left,right in physical pixels.
        depth.f32: row-major metres at depthOffset, depthSize [width,height], no row padding.
        Repeated depthTimestamp references the first stored map. No timestamp means no depth.
        gate indicates app tracking quality, independent of raw data capture.
        """
        let header = "Кадров \(written), карт глубины \(maps), пропущено \(dropped+rejected), сетка \(topology ? "есть" : "отсутствует")"
        let report = Data(([header]+events).joined(separator:"\n").utf8)
        try report.write(to:folder.appending(path:"log.txt"))
        try Data(notes.utf8).write(to:folder.appending(path:"README.txt"))
        let target = folder.deletingLastPathComponent().appending(path:folder.lastPathComponent+".zip")
        var coordination: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt:folder,options:.forUploading,error:&coordination) { temporary in
            do {
                try FileManager.default.copyItem(at:temporary,to:target)
                try FileManager.default.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:target.path)
            } catch { copyError = error }
        }
        if let error = copyError ?? coordination {
            try? FileManager.default.removeItem(at:target)
            throw error
        }
        try? report.write(to:target.deletingPathExtension().appendingPathExtension("txt"),options:[.atomic,.completeFileProtection])
        return Output(url:target,summary:header,incomplete:maps == 0 || !topology)
    }
}
