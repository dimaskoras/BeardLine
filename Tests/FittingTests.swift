import XCTest
@testable import MaskCore

final class FittingTests: XCTestCase {
    func testCatalog() throws {
        let all = Look.catalog
        XCTAssertEqual(all.count,36)
        XCTAssertEqual(Set(all.map(\.id)).count,36)
        XCTAssertEqual(Set(all.map { $0.mask.zones.map(\.points) }).count,36)
        for look in all {
            XCTAssertEqual(try Mask.parse(look.mask.json),look.mask)
            for zone in look.mask.zones {
                let p = zone.points
                func cross(_ a: [Double],_ b: [Double],_ c: [Double]) -> Double {
                    (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
                }
                for i in p.indices {
                    for j in p.indices where j > i+1 && !(i == 0 && j == p.count-1) {
                        let a = p[i], b = p[(i+1)%p.count], c = p[j], d = p[(j+1)%p.count]
                        XCTAssertFalse(cross(a,b,c)*cross(a,b,d) < 0 && cross(c,d,a)*cross(c,d,b) < 0,look.id)
                    }
                }
            }
        }
    }

    func testTransferAndStorage() throws {
        var archive = Archive()
        var fit = Fitting()
        for _ in 0..<72 {
            fit.step(1)
            fit.pin()
            XCTAssertLessThanOrEqual(fit.comparison.count,4)
        }
        fit.selected.mask.zones[0].mm = 31.5
        fit.selected.hair.gray = 0.72
        fit.selected.hair.zoneDensity[0] = 0.25
        fit.favorites.append(fit.selected)
        archive.fitting = fit
        XCTAssertEqual(archive.current,Mask.basic)
        let copy = try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(archive))
        try copy.fitting?.validate()
        XCTAssertEqual(copy.fitting,fit)
        archive.current = fit.shavingMask
        XCTAssertEqual(try Mask.parse(archive.current.json),fit.selected.mask)
    }

    static func fixture() -> Surface {
        var points = [V](), indices = [Int]()
        for row in 0...24 {
            for col in 0...40 {
                let a = Float(col-20)*Float.pi/40
                let radius: Float = 0.075 - max(0,Float(row-17))*0.002
                points.append(V(radius*sin(a),-Float(row)/240,radius*cos(a)))
                let i = row*41+col
                if row < 24 && col < 40 { indices += [i,i+1,i+41,i+41,i+1,i+42] }
            }
        }
        return Surface(vertices:points,indices:indices,pupil:V(0,0,0.075),rightSign:1)
    }

    // Optional, synthetic data only. No camera or profile files are read.
    func testAngles() throws {
        let surface = Self.fixture()
        var svg = "<svg xmlns='http://www.w3.org/2000/svg' width='960' height='650'><rect width='100%' height='100%' fill='#eeeae4'/>"
        for (column,id) in ["duck","goatee","handlebar"].enumerated() {
            let item = try XCTUnwrap(Look.catalog.first { $0.id == id })
            let field = HairField(mask:item.mask,surface:surface)
            for row in 0...1 {
                let yaw: Float = row == 0 ? 0 : 1.32
                let viewer = V(sin(yaw)*0.45,0,cos(yaw)*0.45)
                func xy(_ p: V) -> String {
                    let x = Float(column*320+160)+(p.x*cos(yaw)-p.z*sin(yaw))*1570
                    let y = Float(row*325+26)-p.y*1570
                    return "\(Int(x*10)/10) \(Int(y*10)/10)"
                }
                var grid = "", count = 0
                for i in stride(from:0,to:surface.triangles.count,by:3) {
                    let ids = surface.triangles[i...i+2]
                    let p = surface.neutral[ids.first!]
                    if p.x*viewer.x+p.z*viewer.z < 0 { continue }
                    grid += "M"+ids.map { xy(surface.neutral[$0]) }.joined(separator:"L")+"Z"
                }
                svg += "<path d='\(grid)' fill='#e8c1a6' stroke='#c59780' stroke-width='0.35'/>"
                var paths = Array(repeating:"",count:6)
                for s in field.strands where s.rank < item.hair.density {
                    let p = s.root.sample(surface.neutral)
                    guard s.visible(p,viewer:viewer,axis:surface.axis) else { continue }
                    let length = s.length(item.mask)
                    let end = p+s.growth*length
                    let control = (p+end)*0.5+s.bend*length
                    paths[s.tone+(s.thick ? 3 : 0)] += "M\(xy(p))Q\(xy(control)) \(xy(end))"
                    count += 1
                }
                XCTAssertGreaterThan(count,10,id)
                for i in paths.indices {
                    let color = ["#23180f","#412b1e","#5c392a"][i%3]
                    svg += "<path d='\(paths[i])' fill='none' stroke='\(color)' stroke-width='\(i < 3 ? 0.49 : 0.88)' stroke-opacity='0.83'/>"
                }
            }
        }
        if let file = ProcessInfo.processInfo.environment["BEARDLINE_SVG"] {
            try (svg+"</svg>").write(toFile:file,atomically:true,encoding:.utf8)
        }
    }

    func testImportedLook() throws {
        var fit = Fitting()
        let input = Mask(name:"Своя",symmetric:false,zones:[Mask.basic.zones[0].reflected])
        fit.selected = Look(id:"custom",category:"Мои",mask:try Mask.parse(input.json))
        fit.selected.mask.zones[0].mm = 12.5
        fit.pin()
        XCTAssertEqual(fit.shavingMask.zones[0].points,input.zones[0].points)
        XCTAssertEqual(fit.shavingMask.zones[0].mm,12.5)
        XCTAssertFalse(fit.shavingMask.symmetric)
        let field = HairField(mask:fit.shavingMask,surface:Self.fixture())
        XCTAssertFalse(field.strands.isEmpty)
        XCTAssertTrue(field.strands.allSatisfy { $0.uv.x < 0 })
        fit.step(1)
        XCTAssertEqual(fit.comparison.first?.mask.zones[0].mm,12.5)
        fit.selected.hair.gray = 2
        XCTAssertThrowsError(try fit.validate())
    }

    func testLiveColor() throws {
        let skin = HairColor(rgb:V(0.75,0.54,0.45))
        let cheek = Array(repeating:skin,count:20)
        let dark = HairColor(rgb:V(0.16,0.09,0.05))
        let light = HairColor(rgb:V(0.85,0.84,0.81))
        XCTAssertNil(HairColor.estimate(samples:cheek,skin:cheek))
        XCTAssertNil(HairColor.estimate(samples:[dark],skin:cheek))
        for sample in [dark,light] {
            let estimate = try XCTUnwrap(HairColor.estimate(samples:cheek+Array(repeating:sample,count:30),skin:cheek))
            XCTAssertLessThan(length3(estimate.rgb-sample.rgb),0.001)
        }
        let mixed = light.smoothed(from:dark)
        XCTAssertLessThan(mixed.light,light.light)
        XCTAssertGreaterThan(mixed.light,dark.light)
        XCTAssertEqual(HairColor.pixel(y:16,cb:128,cr:128,video:true).rgb,V.zero)
        XCTAssertEqual(HairColor.pixel(y:255,cb:128,cr:128,video:false).rgb,V(repeating:1))
        var settings = HairSettings()
        settings.source = .head
        settings.apply(mixed)
        XCTAssertEqual(try JSONDecoder().decode(HairSettings.self,from:JSONEncoder().encode(settings)),settings)
    }

    func testCache() {
        var cache = HairCache()
        let mesh = Self.fixture()
        for item in Look.catalog {
            let key = HairCache.key(item.mask)
            cache.insert(HairField(mask:key,surface:mesh),for:key)
            var adjusted = item.mask
            adjusted.zones[0].mm = 0.5
            XCTAssertNotNil(cache.lookup(HairCache.key(adjusted)))
            XCTAssertLessThanOrEqual(cache.count,4)
        }
        XCTAssertNil(cache.lookup(HairCache.key(Look.catalog[0].mask)))
        XCTAssertEqual(cache.count,4)
    }

    func testRoots() {
        let mesh = Self.fixture()
        for look in Look.catalog {
            let hairs = HairField(mask:look.mask,surface:mesh).strands
            XCTAssertFalse(hairs.isEmpty,look.id)
            XCTAssertLessThanOrEqual(hairs.count,HairField.limit)
            XCTAssertTrue(hairs.allSatisfy { $0.root.triangle != nil && HairField.allowed($0.uv) })
        }
        let m = Look.catalog[3].mask
        let a = HairField(mask:m,surface:mesh).strands
        let b = HairField(mask:m,surface:mesh).strands
        XCTAssertEqual(a.map(\.growth),b.map(\.growth))
        XCTAssertEqual(a.map(\.uv),b.map(\.uv))
        XCTAssertTrue(a.contains { ($0.root.sample(mesh.neutral)+$0.growth*$0.length(m)).y < -0.12 })
        for sign: Float in [-1,1] {
            let visible = a.filter { $0.visible($0.root.sample(mesh.neutral),viewer:V(sign*0.4,0,0),axis:mesh.axis) }
            XCTAssertFalse(visible.isEmpty)
            XCTAssertTrue(visible.allSatisfy { $0.uv.x*sign > 0 })
        }
    }
}
