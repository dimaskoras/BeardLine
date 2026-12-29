import XCTest
@testable import MaskCore

final class TrackingTests: XCTestCase {
    private func pose(_ x: Float,_ time: Double) -> TrackedPose {
        TrackedPose(position:V(x,0,-0.4),rotation:Rotation(0,0,0,1),
                    mesh:[V(x,0,0),V(0.03,0,0),V(0,-0.08,0)],time:time)
    }

    func testNoiseAndStep() {
        for fps in [30,60,120] {
            var filter = Stabilizer()
            var raw: Double = 0, smooth: Double = 0
            for i in 0..<(5*fps) {
                let t = Double(i)/Double(fps)
                let noise = 0.0008*sin(2*Double.pi*9*t)+0.0004*cos(2*Double.pi*13*t)
                let out = filter.update(pose(Float(noise),t))
                if i >= fps {
                    raw += noise*noise
                    smooth += Double(out.position.x*out.position.x)
                    XCTAssertEqual(out.position.x,out.mesh[0].x,accuracy:0.000001)
                }
            }
            let step = filter.update(pose(0.04,5))
            let error = abs(0.04-step.position.x)*1000
            let n = Double(4*fps)
            print(String(format:"BENCH %d FPS raw %.3f filtered %.3f step %.3f mm",fps,sqrt(raw/n)*1000,sqrt(smooth/n)*1000,error))
            XCTAssertLessThan(smooth,raw*0.15)
            XCTAssertLessThan(error,6)
            XCTAssertEqual(filter.update(pose(-0.02,6)).position.x,-0.02)
        }
    }

    func testRotationAndReacquisition() {
        var f = Stabilizer()
        _ = f.update(pose(0,1))
        var b = pose(0,1.016)
        b.rotation = Rotation(0,-0.6,0,-0.8)
        let q = f.update(b).rotation
        XCTAssertEqual((q*q).sum(),1,accuracy:0.00001)
        XCTAssertGreaterThan(q.y,0.55)
        b.time = 1.032
        b.mesh[2].y -= 0.02
        XCTAssertLessThan(f.update(b).mesh[2].y,-0.099)
        f = Stabilizer()
        XCTAssertEqual(f.update(b).rotation,b.rotation)
    }

    func testAbsoluteOffset() {
        var c = AxialCorrection()
        for _ in 0..<7 { c.measure(Array(repeating:0.006,count:10)) }
        XCTAssertEqual(c.offset,0)
        for _ in 0..<100 { c.measure(Array(repeating:0.006,count:10)) }
        XCTAssertEqual(c.offset,0.003)
        c.measure([])
        XCTAssertEqual(c.offset,0)
    }

    func testDisplay() {
        for scale: CGFloat in [1,2,3] {
            for zoom: CGFloat in [1,1.7] {
                for flip in [false,true] {
                    let p = PreviewMapping(anchorRightX:20,anchorLeftX:80,override:flip)
                        .map(CGPoint(x:20,y:10),width:100)
                    XCTAssertEqual(p.x,flip ? 80 : 20)
                    let fit = PixelFit(common:.init(1,-1),left:.init(-3,0),right:.init(3,0))
                    for s: Float in [-0.04,0,0.04] {
                        let a = fit.apply(p,side:s,scale:scale,zoom:zoom)
                        XCTAssertEqual((a.x-p.x)*scale*zoom,s == 0 ? 1 : (s > 0 ? 4 : -2),accuracy:0.0001)
                        XCTAssertEqual((a.y-p.y)*scale*zoom,-1,accuracy:0.0001)
                    }
                    let l = fit.apply(p,side:-0.000001,scale:scale,zoom:zoom)
                    let r = fit.apply(p,side:0.000001,scale:scale,zoom:zoom)
                    XCTAssertLessThan(abs(l.x-r.x),0.001)
                }
            }
        }
    }

    func testDropAndBadMap() {
        var gate = DepthGate()
        func record(_ t: Double,_ n: Int) {
            gate.record(timestamp:t,now:t,accepted:Array(repeating:0.4,count:n),total:40)
        }
        record(1,40); record(1.03,40)
        XCTAssertTrue(gate.valid(at:1.04))
        record(1.06,0)
        XCTAssertFalse(gate.valid(at:1.06))
        record(1.09,40)
        XCTAssertFalse(gate.valid(at:1.09))
        record(1.12,40)
        XCTAssertTrue(gate.valid(at:1.12))
        XCTAssertFalse(gate.valid(at:1.3))
    }

    func testLegacy() throws {
        let mask = String(decoding:try JSONEncoder().encode(Mask.basic),as:UTF8.self)
        let data = Data("""
        {"list":[],"current":\(mask),"depth":0.01,"intro":true,"gestures":true,"sensitivity":0.7}
        """.utf8)
        let a = try JSONDecoder().decode(Archive.self,from:data)
        XCTAssertTrue(a.intro && a.gestures)
        XCTAssertEqual(a.current,Mask.basic)
        XCTAssertNil(a.reverseOverlay)
        XCTAssertNil(FaceProfile.load(Data(#"{"vertices":[[0,0,0]],"pupil":[0,0,0],"sign":1}"#.utf8)))
    }

    func testScan() throws {
        let angles = [V.zero,V(0.4,0,0),V(-0.4,0,0),V(0,0,0.2),V(0,-0.3,0),V.zero]
        var q = Quality()
        XCTAssertNil(q.errorMM)
        q.record(0.02)
        XCTAssertEqual(q.confidence,0)
        for _ in 0..<10 { q.record(0.001) }
        func frame(_ i: Int,_ x: Float) -> ScanMeasurement {
            ScanMeasurement(pose:pose(x,Double(i)*0.1),pupil:.zero,sign:1,regions:Array(repeating:q,count:5),neck:nil)
        }
        var scan = FaceScan()
        _ = scan.accept(frame(0,0),angles:angles[1])
        XCTAssertTrue(scan.samples.isEmpty)
        for i in 0..<40 {
            _ = scan.accept(frame(i,i == 7 ? 0.009 : 0),angles:angles[i/8])
        }
        XCTAssertNil(scan.result)
        for i in 40..<48 { _ = scan.accept(frame(i,0.011),angles:.zero) }
        XCTAssertNil(scan.result)
        XCTAssertEqual(scan.samples.count,40)
        for i in 48..<56 { _ = scan.accept(frame(i,0.001),angles:.zero) }
        var profile = try XCTUnwrap(scan.result)
        XCTAssertEqual(profile.vertices[0],.zero)
        XCTAssertGreaterThan(profile.validationMM,0)
        profile.fit.left.x = 2
        XCTAssertEqual(FaceProfile.load(try JSONEncoder().encode(profile))?.fit.left.x,2)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        try profile.write(to:url)
        let saved = try Data(contentsOf:url)
        profile.version = 3
        XCTAssertThrowsError(try profile.write(to:url))
        XCTAssertEqual(try Data(contentsOf:url),saved)
        XCTAssertNil(FaceProfile.load(try JSONEncoder().encode(profile)))
    }

    func testIdentityAndRetry() {
        var scan = FaceScan()
        func sample(_ time: Double,_ sign: Float) -> ScanMeasurement {
            ScanMeasurement(pose:pose(0,time),pupil:.zero,sign:sign,regions:Array(repeating:Quality(),count:5),neck:nil)
        }
        for i in 0..<8 { _ = scan.accept(sample(Double(i),1),angles:.zero) }
        _ = scan.accept(sample(8,1),angles:V(0.3,0,0))
        _ = scan.accept(sample(8,1),angles:V(0.3,0,0))
        XCTAssertEqual(scan.samples.count,9)
        scan.retry()
        XCTAssertEqual(scan.samples.count,8)
        _ = scan.accept(sample(9,-1),angles:V(0.3,0,0))
        XCTAssertTrue(scan.samples.isEmpty)
    }

    func testRestingLipsAndDistinctExpressionHints() {
        var face = ScanExpression(jaw:0.09,smile:0.21,pucker:0.34,puff:0.18,sideways:0.17)
        XCTAssertNil(face.hint)
        face.jaw = 0.6
        XCTAssertEqual(face.hint,"Мягко закройте рот")
        face.jaw = 0
        face.smile = 0.8
        XCTAssertEqual(face.hint,"Расслабьте улыбку")
        face.smile = 0
        face.pucker = 0.8
        XCTAssertEqual(face.hint,"Не вытягивайте губы")
    }

    func testScanMotionAtCameraRates() {
        for fps in [30,60,120] {
            var motion = ScanMotion()
            for i in 0...fps {
                let t = Double(i)/Double(fps)
                let accepted = motion.update(pose(i.isMultiple(of:2) ? 0.0013 : -0.0013,t))
                if t >= 0.12 { XCTAssertTrue(accepted) }
            }
            XCTAssertFalse(motion.update(pose(0.04,1.02)))
            XCTAssertFalse(motion.update(pose(0.04,1.4)))
        }
    }

    func testScanContinuity() {
        let id = UUID()
        var continuity = ScanContinuity()
        XCTAssertFalse(continuity.observe(anchor:id,time:1,valid:true))
        XCTAssertTrue(continuity.observe(anchor:id,time:1.4,valid:false))
        XCTAssertTrue(continuity.observe(anchor:nil,time:1.8,valid:false))
        XCTAssertTrue(continuity.observe(anchor:id,time:2,valid:true))
        XCTAssertFalse(continuity.observe(anchor:UUID(),time:2.1,valid:false))
        XCTAssertFalse(continuity.observe(anchor:id,time:6.1,valid:false))
        XCTAssertFalse(continuity.observe(anchor:id,time:6.2,valid:true))
        XCTAssertFalse(continuity.observe(anchor:id,time:0,valid:true))
    }

    func testEitherSideAndRecoveryAtEight() {
        for sign: Float in [-1,1] {
            var scan = FaceScan()
            var q = Quality()
            q.record(0.002)
            func take(_ angle: V, _ time: Double) {
                let m = ScanMeasurement(pose:pose(0,time),pupil:.zero,sign:1,
                    regions:Array(repeating:q,count:5),neck:nil)
                _ = scan.accept(m,angles:angle)
            }
            for i in 0..<8 { take(.zero,Double(i)*0.1) }
            XCTAssertEqual(scan.samples.count,8)
            take(V(1.2*sign,0,0),0.9)
            XCTAssertEqual(scan.samples.count,8)
            let first = V(0.35*sign,0,0)
            take(first,1)
            take(-first,1.2)
            XCTAssertEqual(scan.samples.count,9)
            scan.retry()
            for i in 0..<8 { take(-first,2+Double(i)*0.1) }
            XCTAssertEqual(scan.angle,.second)
            take(-first,3)
            XCTAssertEqual(scan.samples.count,16)
            for (j,a) in [first,V(0,0,0.22),V(0,-0.28,0),V.zero].enumerated() {
                for i in 0..<8 { take(a,4+Double(j)+Double(i)*0.1) }
            }
            XCTAssertEqual(scan.samples.count,48)
            XCTAssertEqual(scan.result?.valid,true)
        }
    }

    func testNeck() {
        var h = NeckHistory()
        let p = V(0,-0.02,-0.03)
        for _ in 0..<2 { XCTAssertNil(h.update(Array(repeating:p,count:9),chin:.zero)) }
        XCTAssertNotNil(h.update(Array(repeating:p,count:9),chin:.zero))
        XCTAssertNil(h.update(Array(repeating:V(0,-0.02,0.02),count:9),chin:.zero))
        XCTAssertNil(h.update([],chin:.zero))
    }
}
