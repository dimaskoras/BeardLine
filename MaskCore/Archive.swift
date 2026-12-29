import Foundation

struct Record: Codable, Identifiable {
    var id = UUID()
    var mask: Mask
    var star = false
}
struct Archive: Codable {
    var fitting: Fitting?
    var list = [Record]()
    var current = Mask.basic
    var depth: Float = 0
    var reverseOverlay: Bool?
    var intro = false
    var gestures = false
    var sensitivity: Float = 0.5
}
