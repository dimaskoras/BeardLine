#if os(macOS)
import XCTest
import CoreGraphics
import ImageIO
@testable import MaskCore

final class RenderTests: XCTestCase {
    func testShavingPaths() throws {
        guard #available(macOS 13.0, *) else { throw XCTSkip() }
        var v = [V](), ids = [Int]()
        for j in 0...20 {
            for i in 0...36 {
                let a = Float(i-18)*Float.pi/36
                let y = Float(j)/20
                let radius: Float = 0.073 - 0.023*pow(y,4)
                v.append(V(radius*sin(a),-0.11*y,-0.073+radius*cos(a)))
                if i*j != 0 {
                    let n = v.count-1
                    ids += [n-38,n-37,n,n-38,n,n-1]
                }
            }
        }
        let surface = Surface(vertices:v,indices:ids,pupil:.zero,rightSign:1)
        let (field,lips) = surface.shavingArea(neckDepth:0)
        let size = CGSize(width:350,height:330)
        let ctx = try XCTUnwrap(CGContext(data:nil,width:1050,height:330,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(gray:0.12,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:1050,height:330))
        ctx.translateBy(x:0,y:330)
        ctx.scaleBy(x:1,y:-1)
        for (index,yaw) in [Float(-0.65),0,0.65].enumerated() {
            let viewer = V(-0.4*sin(yaw),0,0.4*cos(yaw)+surface.axis)
            func project(_ p: V) -> CGPoint {
                let x = p.x*cos(yaw)+(p.z-surface.axis)*sin(yaw)
                return CGPoint(x:175+CGFloat(x)*1850,y:28-CGFloat(p.y)*1850)
            }
            for (n,m) in Mask.styles.enumerated() {
                let p = try XCTUnwrap(BeardPaths(rings:surface.rings(m,neck:0),zone:nil,field:field,lips:lips,reflected:[],
                    vertices:v,viewer:viewer,axis:surface.axis,project:project))
                let shave = try XCTUnwrap(p.shave)
                XCTAssertFalse(shave.isEmpty,m.name)
                XCTAssertFalse(p.retained.isEmpty,m.name)
                if n != 0 { continue }
                if index == 1 {
                    let chin = CGPoint(x:175,y:214)
                    XCTAssertTrue(p.retained.contains(chin))
                    XCTAssertFalse(shave.contains(chin))
                    XCTAssertFalse(shave.contains(CGPoint(x:175,y:155)))
                    XCTAssertTrue(shave.contains(CGPoint(x:175,y:265)))
                }
                ctx.saveGState()
                ctx.translateBy(x:CGFloat(index)*size.width,y:0)
                ctx.setFillColor(red:0.1,green:0.8,blue:0.65,alpha:0.5)
                ctx.addPath(p.retained); ctx.fillPath()
                ctx.saveGState()
                ctx.addPath(shave); ctx.clip(using:.evenOdd)
                ctx.setStrokeColor(red:1,green:0.36,blue:0.27,alpha:1)
                ctx.setLineWidth(2); ctx.addPath(BeardPaths.hatch(size:size)); ctx.strokePath()
                ctx.restoreGState()
                ctx.setStrokeColor(red:0.12,green:1,blue:0.77,alpha:1)
                ctx.setLineWidth(2.5); ctx.addPath(p.solid); ctx.strokePath()
                ctx.setLineDash(phase:0,lengths:[5,5]); ctx.addPath(p.dashed); ctx.strokePath()
                ctx.restoreGState()
            }
        }
        if let path = ProcessInfo.processInfo.environment["BEARDLINE_QA"] {
            let url = URL(fileURLWithPath:path)
            let target = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil))
            CGImageDestinationAddImage(target,try XCTUnwrap(ctx.makeImage()),nil)
            XCTAssertTrue(CGImageDestinationFinalize(target))
        }
    }
}
#endif
