import Foundation
extension Mask {
    static let styles: [Mask] = {
        let beard = basic.zones[0]
        let lip = Zone(type: .mustache, mm: 4, points: [[0,0.49],[0.07,0.47],[0.16,0.5],[0.24,0.56],[0.25,0.65],[0.2,0.61],[0.1,0.56],[0,0.57]])
        let chin = Zone(type: .chin, mm: 8, points: [[0,0.73],[0.1,0.72],[0.18,0.66],[0.24,0.65],[0.27,0.9],[0.2,1.02],[0.1,1.08],[0,1.09]])
        let side = Zone(type: .sideburn, mm: 5, points: [[0.67,0.1],[0.84,0.08],[0.88,0.24],[0.84,0.48],[0.78,0.59],[0.65,0.54],[0.7,0.38],[0.69,0.24]])
        let jaw = Zone(type: .beard, mm: 3, points: [[0,0.89],[0.23,0.82],[0.54,0.62],[0.79,0.32],[0.85,0.45],[0.68,0.82],[0.36,1.01],[0,1.06]])
        func style(_ name: String,_ zones: [Zone],_ mm: Double? = nil) -> Mask {
            Mask(name: name, zones: zones.map { Zone(type: $0.type, mm: mm ?? $0.mm, points: $0.points) })
        }
        var point = chin
        point.points = chin.points.map { [$0[0]*0.57, $0[1]] }
        var broad = lip
        broad.points = lip.points.map { [$0[0]*1.3, $0[1]+0.015] }
        var full = beard
        full.points = [[0,0.7],[0.14,0.68],[0.23,0.52],[0.52,0.36],[0.8,0.16],[0.89,0.42],[0.77,0.8],[0.45,1.1],[0,1.26]]
        return [basic,style("Щетина",[beard,lip],2),style("Полная",[full,lip,side],12),
                style("Эспаньолка",[chin,lip]),style("Ван Дейк",[point,broad]),
                style("Только усы",[lip]),style("Широкие усы",[broad],7),
                style("Якорь",[jaw,point,lip]),style("По челюсти",[jaw]),
                style("Бакенбарды",[side]),style("Островок",[point],4),
                style("Бальбо",[beard,broad],9)]
    }()
}
struct Fit: Equatable {
    var cheeks = 0.0, neck = 0.0, lip = 0.0, side = 0.0, length = 0.0
    func apply(_ source: Mask) -> Mask {
        var m = source
        for i in m.zones.indices {
            let z = source.zones[i]
            if length > 0 { m.zones[i].mm = length }
            m.zones[i].points = z.points.map { p in
                var y = p[1]
                if z.type == .mustache { y += lip }
                else if z.type == .sideburn { y += side * min(1,y*2) }
                else if y > 0.87 { y += neck * min(1,(y-0.87)*5) }
                else if abs(p[0]) > 0.65 { y += side }
                else if z.type == .beard { y += cheeks }
                return [p[0],min(1.6,max(0,y))]
            }
        }
        return m
    }
}
