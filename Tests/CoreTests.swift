import XCTest
@testable import MaskCore
final class CoreTests: XCTestCase {
    func testMirror() {
        XCTAssertEqual(Mask.basic.expanded.count, 2)
        XCTAssertEqual(Mask.basic.zones[0].reflected.reflected, Mask.basic.zones[0])
    }
}
