import XCTest
@testable import MaskCore

final class TraceTests: XCTestCase {
    func testCadenceAndGaps() {
        for fps in [30,60,120] {
            var clock = TraceClock()
            var times = [Int64]()
            for i in 0...fps*21 {
                let t = 550+Double(i)/Double(fps)
                if let value = clock.sample(t) { times.append(value) }
                XCTAssertNil(clock.sample(t))
            }
            XCTAssertEqual(times.count,300)
            XCTAssertEqual(times.first,0)
            XCTAssertEqual(times.last,19_933_333)
        }
        var clock = TraceClock()
        XCTAssertNil(clock.sample(.nan))
        XCTAssertEqual(clock.sample(1),0)
        XCTAssertEqual(clock.sample(2.5),1_500_000)
        XCTAssertNil(clock.sample(2))
    }

    func testDepthAndMeshLayout() {
        let map: [Float] = [0.35,0.42,99,0.4,.nan,99]
        let bytes = map.withUnsafeBytes { TraceData.depth($0.baseAddress!,width:2,height:2,stride:12) }
        XCTAssertEqual(bytes.count,16)
        let depth = bytes.withUnsafeBytes { raw in
            (0..<4).map { raw.loadUnaligned(fromByteOffset:$0*4,as:Float.self) }
        }
        XCTAssertEqual(Array(depth.prefix(3)),[0.35,0.42,0.4])
        XCTAssertTrue(depth[3].isNaN)
        let mesh = TraceData.mesh([V(1,2,3),V(4,5,6)],screen:[CGPoint(x:120,y:220)])
        XCTAssertEqual(mesh.count,40)
        let floats = mesh.withUnsafeBytes { raw in
            (0..<10).map { raw.loadUnaligned(fromByteOffset:$0*4,as:Float.self) }
        }
        XCTAssertEqual(Array(floats.prefix(8)),[1,2,3,120,220,4,5,6])
        XCTAssertTrue(floats[8].isNaN && floats[9].isNaN)
    }
}
