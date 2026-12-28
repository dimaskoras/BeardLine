import Foundation

enum Kind: String, Codable, CaseIterable {
    case beard, mustache, chin, sideburn
    var title: String {
        switch self {
        case .beard: return "Борода"
        case .mustache: return "Усы"
        case .chin: return "Подбородок"
        case .sideburn: return "Бакенбарды"
        }
    }
}
struct Zone: Codable, Equatable {
    var type: Kind
    var mm: Double
    var points: [[Double]]
    var reflected: Zone {
        Zone(type: type, mm: mm, points: points.map { [-$0[0], $0[1]] })
    }
}
struct Mask: Codable, Equatable {
    var v = 1
    var name: String
    var symmetric = true
    var zones: [Zone]
    var expanded: [Zone] { symmetric ? zones.flatMap { [$0, $0.reflected] } : zones }
    static let oldShort = Zone(type:.beard,mm:6,points:[[0,0.78],[0.14,0.74],[0.24,0.56],[0.48,0.46],[0.78,0.23],[0.86,0.32],[0.73,0.74],[0.38,1.02],[0,1.14]])
    static let basic = Mask(name: "Короткая", zones: [
        Zone(type: .beard, mm: 6, points: [[0,0.74],[0.09,0.73],[0.17,0.68],[0.23,0.55],[0.31,0.51],[0.46,0.44],[0.60,0.33],[0.70,0.19],[0.76,0.20],[0.77,0.38],[0.72,0.56],[0.62,0.72],[0.50,0.84],[0.34,0.95],[0.18,1.01],[0,1.035]])
    ])
}
