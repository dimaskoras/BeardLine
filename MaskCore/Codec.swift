import Foundation

struct Problem: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
extension Mask {
    static let prompt = """
    По приложенным фото (анфас и профили) опиши форму бороды и усов. Ответь только JSON без пояснений и markdown:
    {"v":1,"name":"","symmetric":true,"zones":[{"type":"beard|mustache|chin|sideburn","mm":6,"points":[[x,y]]}]}
    zones: замкнутые полигоны, где волосы остаются, 8–30 точек.
    x: вдоль поверхности лица, 0 = центр, 1 = козелок уха справа у самого человека (на незеркальном анфасе это слева), -1 = слева.
    y: 0 = линия зрачков, 1 = низ подбородка, 1–1.6 = шея.
    symmetric=true: только x>=0. Если форма несимметрична: false и обе стороны.
    mm: примерная длина. Чего не видно, не выдумывай.
    """
    static func parse(_ text: String) throws -> Mask {
        guard text.utf8.count <= 256000 else { throw Problem("Файл больше 256 КБ") }
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("```"),raw.hasSuffix("```"),raw.count >= 6 {
            raw = String(raw.dropFirst(3).dropLast(3))
            if raw.lowercased().hasPrefix("json") { raw.removeFirst(4) }
        }
        do {
            var m = try JSONDecoder().decode(Mask.self,from:Data(raw.utf8))
            if m.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { m.name = "Моя маска" }
            try m.validate()
            return m
        } catch DecodingError.keyNotFound(let k,_) {
            throw Problem("Не хватает поля \(k.stringValue)")
        } catch DecodingError.dataCorrupted(let c) {
            throw Problem(c.codingPath.last?.stringValue == "type" ? "Тип зоны должен быть beard, mustache, chin или sideburn" : "Проверьте скобки, кавычки и запятые в JSON")
        } catch DecodingError.typeMismatch(_,let c) {
            throw Problem("Неверный формат поля " + c.codingPath.map(\.stringValue).joined(separator: "."))
        } catch DecodingError.valueNotFound(_,_) { throw Problem("Замените null значением") }
    }
    func validate() throws {
        guard v == 1 else { throw Problem("Поддерживается версия v = 1") }
        guard (1...32).contains(zones.count) else { throw Problem("Нужно от 1 до 32 зон") }
        for (i,z) in zones.enumerated() {
            let prefix = "Зона \(i+1). "
            guard (0...100).contains(z.mm) else { throw Problem(prefix+"Длина от 0 до 100 мм") }
            guard (8...30).contains(z.points.count) else { throw Problem(prefix+"Нужно от 8 до 30 точек") }
            var area = 0.0
            for (j,p) in z.points.enumerated() {
                guard p.count == 2, ((symmetric ? 0.0 : -1.0)...1).contains(p[0]),(0...1.6).contains(p[1]) else {
                    throw Problem(prefix+"Точка \(j+1) должна быть парой [x,y]. x от \(symmetric ? 0 : -1) до 1, y от 0 до 1.6")
                }
                if j > 0 {
                    let prev = z.points[j-1]
                    area += prev[0]*p[1]-prev[1]*p[0]
                }
            }
            let a = z.points[0], b = z.points[z.points.count-1]
            guard abs(area+b[0]*a[1]-b[1]*a[0]) > 0.000001 else { throw Problem(prefix+"Контур не охватывает площадь") }
        }
    }
    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return (try? String(decoding:encoder.encode(self),as:UTF8.self)) ?? ""
    }
}
