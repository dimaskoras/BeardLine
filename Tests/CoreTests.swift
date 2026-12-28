import XCTest
@testable import MaskCore
final class CoreTests: XCTestCase {
    func testMirror() {
        XCTAssertEqual(Mask.basic.expanded.count, 2)
        XCTAssertEqual(Mask.basic.zones[0].reflected.reflected, Mask.basic.zones[0])
    }
    func testBinding() {
        let v = [V(-0.04,0,0.04),V(0.04,0,0.04),V(0,-0.1,0.04)]
        let s = Surface(vertices:v,indices:[0,1,2],pupil:V(0,0,0.03),rightSign:1)
        let a = s.bind(UV(0,0.5))
        XCTAssertEqual(a.triangle,0)
        XCTAssertEqual(a.sample(v).y,-0.05,accuracy:0.0001)
        XCTAssertEqual(a.sample(v.map { $0 + V(1,0,0) }).x,1,accuracy:0.0001)
        XCTAssertNil(s.bind(UV(0,1.4)).triangle)
    }
    func testParsing() throws {
        for m in Mask.styles {
            XCTAssertEqual(try Mask.parse("```json\n"+m.json+"\n```"),m)
        }
        var bad = Mask.basic
        bad.zones[0].points[0] = [-0.1,1]
        XCTAssertThrowsError(try Mask.parse(bad.json))
        bad.symmetric = false
        XCTAssertNoThrow(try Mask.parse(bad.json))
        bad.zones[0].points[0] = [0]
        XCTAssertThrowsError(try Mask.parse(bad.json))
        XCTAssertThrowsError(try Mask.parse("{}"))
    }
    func testHandsFree() {
        XCTAssertEqual(Command.match("Далше!"),.next)
        XCTAssertEqual(Command.match("ФОТО."),.photo)
        XCTAssertNil(Command.match("сделай фото"))
        var gate = GestureGate()
        XCTAssertNil(gate.update(blink:1,brow:0,sensitivity:0.5,time:0))
        XCTAssertNil(gate.update(blink:1,brow:0,sensitivity:0.5,time:0.2))
        XCTAssertEqual(gate.update(blink:1,brow:0,sensitivity:0.5,time:0.9),.next)
        XCTAssertNil(gate.update(blink:1,brow:0,sensitivity:0.5,time:2))
        XCTAssertNil(gate.update(blink:0,brow:0,sensitivity:0.5,time:3))
        XCTAssertEqual(gate.update(blink:0,brow:1,sensitivity:0.5,time:4),.back)
    }
    func testRecordedHorizontalMotion() {
        // Normalised recording measurements: outline centre and approximate chin.
        let positions: [(CGFloat,CGFloat)] = [(0.568,0.446),(0.643,0.389),(0.476,0.571),(0.623,0.406),
            (0.672,0.337),(0.747,0.230),(0.670,0.320),(0.611,0.405),(0.341,0.600),(0.403,0.578),(0.414,0.671)]
        for width: CGFloat in [440,880,1320] {
            var errors = [CGFloat]()
            for (x,expected) in positions {
                for mirrored in [true,false] {
                    let mapping = PreviewMapping(anchorRightX:mirrored ? 80 : 20,anchorLeftX:mirrored ? 20 : 80)
                    let p = mapping.map(CGPoint(x:(mirrored ? x : 1-x)*width,y:300),width:width)
                    XCTAssertEqual(p.x/width,1-x,accuracy:0.001)
                    errors.append(abs(p.x/width-expected))
                    XCTAssertEqual(p.y,300)
                }
            }
            XCTAssertLessThan(errors.sorted()[errors.count/2],0.03)
            XCTAssertLessThan(errors.max() ?? 1,0.1)
        }
    }
    func testOneBoundaryWithoutCenterSeam() {
        for mask in Mask.styles {
            for z in mask.zones {
                let paths = z.perimeters(symmetric:true)
                let touches = z.points.first?[0] == 0 && z.points.last?[0] == 0
                XCTAssertEqual(paths.count,touches ? 1 : 2)
                for path in paths {
                    for i in path.indices {
                        XCTAssertFalse(path[i].x == 0 && path[(i+1)%path.count].x == 0)
                    }
                }
            }
        }
        XCTAssertEqual(Mask.basic.zones[0].perimeters(symmetric:false)[0].count,16)
    }
    func testProfileClipping() {
        let points = [V(-0.08,0,0),V(0,0,0.08),V(0.08,0,0),V(0,-0.08,0.07)]
        let ring = Ring(zone:0,samples:points.map { Attachment(local:$0) })
        for sign: Float in [-1,1] {
            let polygon = ring.visible(vertices:[],viewer:V(sign*0.35,0,0.25),axis:0)
            XCTAssertGreaterThanOrEqual(polygon.count,3)
            XCTAssertFalse(polygon.contains { $0.point.x*sign < -0.079 })
            XCTAssertTrue(polygon.contains { $0.point.x*sign > 0.079 })
        }
    }
    func testNeckContinuity() {
        let v = [V(-0.06,0,0.02),V(0.06,0,0.02),V(0,-0.1,0.05),V(0.04,-0.075,0.04)]
        let s = Surface(vertices:v,indices:[0,1,2],pupil:V(0,0,0.03),rightSign:1)
        var previous = s.bind(UV(0,1.1)).local
        for i in 1...600 {
            let next = s.bind(UV(Float(i)/1000,1.1)).local
            XCTAssertLessThan(abs(next.x-previous.x),0.001)
            XCTAssertLessThan(abs(next.z-previous.z),0.001)
            previous = next
        }
    }
    func testDepthDropAndRecovery() {
        var gate = DepthGate()
        let good = [Float](repeating:0.4,count:80)
        gate.record(timestamp:1,now:1,accepted:good,total:100)
        gate.record(timestamp:1,now:1.01,accepted:good,total:100)
        XCTAssertFalse(gate.valid(at:1.01))
        gate.record(timestamp:1.05,now:1.05,accepted:good,total:100)
        XCTAssertTrue(gate.valid(at:1.15))
        gate.record(timestamp:1.35,now:1.35,accepted:[],total:100)
        XCTAssertFalse(gate.valid(at:1.5))
        gate.record(timestamp:1.06,now:2,accepted:good,total:100)
        XCTAssertFalse(gate.valid(at:2))
        gate.record(timestamp:2,now:2,accepted:good,total:100)
        XCTAssertFalse(gate.valid(at:2))
        gate.record(timestamp:2.04,now:2.04,accepted:good,total:100)
        XCTAssertTrue(gate.valid(at:2.04))
        XCTAssertEqual(gate.distance,0.4)
    }
    func testRejectInvalidDepth() {
        for value: Float in [.nan,.infinity,0,0.03,0.75,4] {
            XCTAssertFalse(DepthGate.agrees(value,expected:0.4))
        }
        XCTAssertTrue(DepthGate.agrees(0.412,expected:0.4))
    }
}
