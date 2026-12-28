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
}
