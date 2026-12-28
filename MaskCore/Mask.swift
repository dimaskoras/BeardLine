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
    static let basic = Mask(name: "Короткая", zones: [
        Zone(type: .beard, mm: 6, points: [[0,0.78],[0.14,0.74],[0.24,0.56],[0.48,0.46],[0.78,0.23],[0.86,0.32],[0.73,0.74],[0.38,1.02],[0,1.14]])
    ])
}
