import XCTest
@testable import MaskCore

final class ShavingTests: XCTestCase {
    func testPlan() {
        var mask = Mask.basic
        mask.zones.append(Zone(type:.mustache,mm:2.5,points:[[0,0.5],[0.2,0.52],[0,0.56]]))
        let list = ShaveStep.plan(mask)
        XCTAssertEqual(list.filter { $0.zone == nil }.map(\.part),ShavePart.allCases)
        XCTAssertEqual(list.filter { $0.part == .lip }.compactMap(\.mm),[2.5])
        XCTAssertFalse(ShaveStep.plan(.basic).contains { $0.part == .lip })
        mask.zones = [mask.zones[1]]
        XCTAssertEqual(ShaveStep.plan(mask).map(\.part),[.lip,.lip])
        mask.symmetric = false
        mask.zones = [Zone(type:.sideburn,mm:0,points:[[-0.8,0.3],[-0.65,0.27],[-0.68,0.54]])]
        XCTAssertEqual(ShaveStep.plan(mask).map(\.part),[.left,.left])
        mask.zones = mask.zones.map(\.reflected)
        XCTAssertEqual(ShaveStep.plan(mask).map(\.part),[.right,.right])
        XCTAssertEqual(ShaveStep.plan(mask).last?.mm,0)
        for look in Look.catalog {
            XCTAssertEqual(Set(ShaveStep.plan(look.mask).compactMap(\.zone)),Set(look.mask.zones.indices))
        }
    }
    func testWorkRegion() {
        let centers: [UV] = [UV(-0.5,0.5),UV(0.5,0.5),UV(0,1.1),UV(0,0.5),UV(0,0.9)]
        for part in ShavePart.allCases {
            let outside = ShaveStep(part:part,zone:nil,mm:nil)
            XCTAssertTrue(outside.includes(centers[part.rawValue],mask:.basic))
        }
        let lip = Mask(name:"Усы",zones:[Zone(type:.mustache,mm:4,points:[[0,0.5],[0.2,0.5],[0.2,0.55]])])
        for step in ShaveStep.plan(lip) {
            XCTAssertTrue(step.includes(UV(0.15,0.52),mask:lip))
        }
    }
    func testHandToolBackgroundAndHoles() {
        var grid = DepthStencil()
        let face = Array(repeating:Float(0.42),count:5)
        var map = Array(repeating:face,count:100)
        for i in 0..<100 {
            if i%10 < 3 { map[i] = Array(repeating:0.36,count:5) }
            if i%10 == 6 { map[i] = [0.40,0.40,0.40,0.42,0.42] }
            if i%10 == 9 { map[i] = Array(repeating:0.8,count:5) }
        }
        map[5] = [.nan,0,0.42,0.42,.nan]
        map[8][0] = 0.25
        let r = map.map { DepthStencil.residual($0,expected:0.42) }
        for _ in 0..<3 {
            let clear = grid.update(r)
            XCTAssertEqual(clear.filter { $0 }.count,49)
            XCTAssertFalse(clear[5])
            XCTAssertTrue(clear[8])
        }
        let clean = Array<Float?>(repeating:0,count:100)
        XCTAssertFalse(grid.update(clean)[6])
        XCTAssertTrue(grid.update(clean).allSatisfy { $0 })
    }
    func testZoomAndFit() {
        var z = ShaveZoom()
        let size = CGSize(width:400,height:800)
        let focus = CGPoint(x:80,y:500)
        let fit = PixelFit(common:SIMD2(8,-5),left:SIMD2(3,2),right:SIMD2(-2,1))
        for i in 0..<120 {
            z.update(center:focus,size:size,time:Double(i)/60,locked:false)
            XCTAssertLessThanOrEqual(abs(z.shift.x),200*(z.scale-1)+0.001)
            XCTAssertTrue((1...1.65).contains(z.scale))
            let p = fit.apply(focus,side:-0.05,scale:3,zoom:z.scale)
            XCTAssertEqual((p.x-focus.x)*3*z.scale,11,accuracy:0.001)
            XCTAssertEqual((p.y-focus.y)*3*z.scale,-3,accuracy:0.001)
        }
        let shift = z.shift
        z.update(center:.zero,size:size,time:3,locked:true)
        XCTAssertEqual(z.shift,shift)
        z.update(center:CGPoint(x:81,y:501),size:size,time:4,locked:false)
        XCTAssertEqual(z.shift.y,shift.y,accuracy:0.01)
        for i in 0..<100 { z.update(center:nil,size:size,time:5+Double(i)/60,locked:false) }
        XCTAssertEqual(z.scale,1)
        XCTAssertEqual(z.shift,.zero)
    }
    func testPromptRate() {
        var g = PromptGate()
        XCTAssertTrue(g.allow("Шея",lost:false,time:0))
        XCTAssertFalse(g.allow("Усы",lost:false,time:1))
        XCTAssertTrue(g.allow("Потеря",lost:true,time:1))
        XCTAssertTrue(g.allow("Усы",lost:false,time:4))
        XCTAssertFalse(g.allow("Потеря",lost:true,time:6))
        XCTAssertFalse(g.allow("Усы",lost:false,time:20))
    }
    // A straight colour edge registered to a depth step is not unique to a tool.
    func testRGBDepthAmbiguity() {
        let skin = HairColor.pixel(y:155,cb:110,cr:150,video:false)
        let metal = HairColor.pixel(y:66,cb:128,cr:128,video:false)
        let card = HairColor.pixel(y:42,cb:120,cr:125,video:false)
        func support(_ object: HairColor, _ depth: Float) -> Int {
            var rows = 0
            for y in 0..<24 {
                let rgb = (0..<32).map { $0 < 16 ? skin : object }
                let z: [Float] = (0..<32).map { $0 < 16 ? 0.41 : depth+Float(y%3)*0.0005 }
                if (1..<32).contains(where:{ x in
                    abs(rgb[x].light-rgb[x-1].light) > 0.18 && z[x-1]-z[x] > 0.008
                }) { rows += 1 }
            }
            return rows
        }
        XCTAssertEqual(support(metal,0.39),24)
        XCTAssertEqual(support(card,0.39),24)
        XCTAssertEqual(support(skin,0.36),0)
        XCTAssertEqual(support(metal,0.41),0)
    }
    func testUnconfirmedEdge() {
        var candidate = EdgeEvidence(registered:false,confidence:1,stableFrames:20,distanceMM:1)
        XCTAssertFalse(candidate.warn)
        candidate.registered = true
        candidate.distanceMM = nil
        XCTAssertFalse(candidate.warn)
        candidate.distanceMM = 2
        candidate.confidence = 0.8
        XCTAssertFalse(candidate.warn)
        candidate.confidence = 0.99
        candidate.stableFrames = 1
        XCTAssertFalse(candidate.warn)
    }
}
