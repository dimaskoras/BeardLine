import UIKit
import QuartzCore
extension Camera {
    func render(_ project: (V)->CGPoint) {
        let solid = UIBezierPath(), dashed = UIBezierPath()
        for line in segments where !line.seam {
            var last: CGPoint?
            var low = false
            for a in line.samples {
                let point = project(a.sample(vertices))
                if let last {
                    let stroke = low || a.triangle == nil ? dashed : solid
                    stroke.move(to: last)
                    stroke.addLine(to: point)
                }
                last = point
                low = a.triangle == nil
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ink.isHidden = false
        estimated.isHidden = false
        ink.path = solid.cgPath
        estimated.path = dashed.cgPath
        CATransaction.commit()
    }
}
