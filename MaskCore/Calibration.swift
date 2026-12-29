import Foundation

enum Area: Int, CaseIterable, Codable {
    case left, right, center, chin, neck
    var title: String { ["Левая щека","Правая щека","Центр","Подбородок","Шея"][rawValue] }
    static func at(_ p: V, sign: Float, bottom: Float) -> Area {
        if p.y < bottom+0.026 && abs(p.x) < 0.045 { return .chin }
        if abs(p.x) < 0.021 { return .center }
        return p.x*sign < 0 ? .left : .right
    }
}

struct Quality: Codable {
    var total = 0, measured = 0, close = 0
    var absolute: Double = 0
    var coverage: Double { Double(measured)/Double(max(1,total)) }
    var confidence: Double { Double(close)/Double(max(1,measured)) }
    var errorMM: Double? { measured > 0 ? absolute*1000/Double(measured) : nil }
    mutating func record(_ residual: Float?) {
        total += 1
        guard let d = residual, d.isFinite else { return }
        measured += 1
        absolute += Double(abs(d))
        if abs(d) <= 0.012 { close += 1 }
    }
    mutating func merge(_ q: Self) {
        total += q.total
        measured += q.measured
        close += q.close
        absolute += q.absolute
    }
}

struct FaceProfile: Codable {
    var version = 2
    let vertices: [V]
    let pupil: V
    let sign: Float
    let regions: [Quality]
    let validationMM: Float
    let neck: V?
    var fit = PixelFit()
    var valid: Bool {
        version == 2 && (3...10000).contains(vertices.count) && abs(sign) == 1 &&
        length3(pupil) < 0.3 && vertices.allSatisfy { length3($0) < 0.35 } &&
        regions.count == Area.allCases.count && regions.allSatisfy {
            $0.total >= $0.measured && $0.measured >= $0.close && $0.close >= 0 && $0.absolute >= 0
        } && (0...5).contains(validationMM) && fit.valid && length3(neck ?? .zero) < 0.35
    }
    func write(to url: URL) throws {
        let data = try JSONEncoder().encode(self)
        guard Self.load(data) != nil else { throw Problem("Профиль не прошёл проверку") }
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtection])
        #else
        try data.write(to:url,options:.atomic)
        #endif
    }
    static func load(_ data: Data) -> Self? {
        guard let p = try? JSONDecoder().decode(Self.self,from:data), p.valid else { return nil }
        return p
    }
}

// ARKit weights are independent. Lip shape at rest is not a jaw aperture.
struct ScanExpression {
    var jaw: Float
    var smile: Float
    var pucker: Float
    var puff: Float
    var sideways: Float

    var hint: String? {
        if jaw >= 0.26 { return "Мягко закройте рот" }
        if smile >= 0.55 { return "Расслабьте улыбку" }
        if puff >= 0.55 { return "Расслабьте щёки" }
        if pucker >= 0.65 { return "Не вытягивайте губы" }
        if sideways >= 0.45 { return "Верните челюсть в центр" }
        return nil
    }
}

struct ScanMotion {
    private var reference: TrackedPose?
    private var steady = false
    mutating func update(_ pose: TrackedPose) -> Bool {
        guard let start = reference, pose.time > start.time, pose.time-start.time < 0.16 else {
            reference = pose
            steady = false
            return false
        }
        let dt = pose.time-start.time
        let travel = pose.movement(from:start)
        if travel > 0.012 {
            reference = pose
            steady = false
        } else if dt >= 0.075 {
            steady = travel < Float(dt)*0.14
            reference = pose
        }
        return steady
    }
}

// Drop sensor state immediately. Retain the scan only for a brief gap on
// the same anchor. FaceScan still checks geometry on every accepted sample.
struct ScanContinuity {
    private var tracked: UUID?
    private var lastGood = -Double.infinity
    mutating func observe(anchor: UUID?, time: Double, valid: Bool) -> Bool {
        let resume = tracked != nil && (anchor == nil || tracked == anchor)
            && time >= lastGood && time-lastGood <= 4
        if valid, let anchor {
            tracked = anchor
            lastGood = time
        }
        return resume
    }
}

enum ScanAngle: Int, CaseIterable {
    case front, first, second, tilt, up, check
    var hint: String {
        ["Смотрите прямо, расслабьте лицо","Поверните голову в любую сторону",
         "Поверните голову в другую сторону","Слегка наклоните голову к плечу",
         "Приподнимите подбородок, откройте шею","Снова прямо. Проверяем сетку"][rawValue]
    }
    func accepts(_ a: V) -> Bool {
        let front = abs(a.x) < 0.14 && abs(a.y) < 0.16
        switch self {
        case .front,.check: return front && abs(a.z) < 0.12
        case .first,.second:
            let yaw = self == .first ? a.x : -a.x
            return (0.25...0.63).contains(yaw) && abs(a.y) < 0.24 && abs(a.z) < 0.2
        case .tilt: return front && (0.14...0.38).contains(abs(a.z))
        case .up: return abs(a.x) < 0.2 && (-0.55 ... -0.16).contains(a.y) && abs(a.z) < 0.18
        }
    }
}

struct ScanMeasurement {
    let pose: TrackedPose
    let pupil: V
    let sign: Float
    let regions: [Quality]
    let neck: V?
}

struct FaceScan {
    static let quota = 8
    private(set) var samples = [ScanMeasurement]()
    private(set) var result: FaceProfile?
    var angle: ScanAngle { ScanAngle(rawValue:samples.count/Self.quota) ?? .check }
    private var firstYawSign: Float?
    var hint: String {
        if angle == .first && firstYawSign != nil { return "Удерживайте первый поворот" }
        return angle.hint
    }
    private func oriented(_ a: V) -> V {
        let sign = firstYawSign ?? (a.x < 0 ? Float(-1) : 1)
        return V(a.x*sign,a.y,a.z)
    }
    func guidance(_ a: V) -> String? {
        let v = oriented(a)
        if angle.accepts(v) { return nil }
        switch angle {
        case .front,.check:
            if abs(a.x) >= 0.14 { return "Повернитесь лицом к камере" }
            if abs(a.z) >= 0.12 { return "Выровняйте голову по вертикали" }
        case .first,.second:
            let yaw = angle == .first ? v.x : -v.x
            if yaw < 0 { return angle == .first ? "Вернитесь к первому повороту" : "Повернитесь в противоположную сторону" }
            if yaw < 0.25 { return "Поверните чуть сильнее, примерно на 20°" }
            if yaw > 0.63 { return "Слишком далеко. Чуть вернитесь к центру" }
            if abs(a.z) >= 0.2 { return "Не наклоняйте голову к плечу" }
        case .tilt:
            if abs(a.x) >= 0.14 { return "Сначала повернитесь лицом к камере" }
            if abs(a.z) < 0.14 { return "Наклоните к плечу примерно на 12°" }
            if abs(a.z) > 0.38 { return "Уменьшите наклон к плечу" }
        case .up:
            if abs(a.x) >= 0.2 || abs(a.z) >= 0.18 { return "Выровняйте голову и смотрите перед собой" }
            return a.y < -0.55 ? "Чуть опустите подбородок" : "Поднимите подбородок чуть выше"
        }
        return a.y < 0 ? "Чуть опустите подбородок" : "Чуть поднимите подбородок"
    }
    mutating func retry() {
        let start = angle.rawValue*Self.quota
        samples.removeSubrange(start...)
        if start <= Self.quota { firstYawSign = nil }
        result = nil
    }
    mutating func accept(_ m: ScanMeasurement, angles: V) -> String? {
        guard result == nil else { return hint }
        if let message = guidance(angles) { return message }
        let mesh = m.pose.mesh
        guard mesh.count >= 3, mesh.allSatisfy({ length3($0) < 0.35 }),
              m.regions.count == Area.allCases.count else { return "Покажите всё лицо" }
        if let last = samples.last, m.pose.time-last.pose.time < 0.055 { return nil }
        if let first = samples.first {
            guard first.sign == m.sign, first.pose.mesh.count == mesh.count,
                  length3(first.pupil-m.pupil) < 0.008 else {
                self = Self()
                return "Изменилось лицо. Начните анфас"
            }
            let distances = mesh.indices.map { length3(first.pose.mesh[$0]-mesh[$0]) }.sorted()
            if distances[mesh.count*9/10] > 0.012 {
                self = Self()
                return "Изменилась форма лица. Расслабьтесь и начните анфас"
            }
        }
        if samples.count == Self.quota { firstYawSign = angles.x < 0 ? -1 : 1 }
        samples.append(m)
        guard samples.count == Self.quota*ScanAngle.allCases.count else { return nil }
        let training = samples.dropLast(Self.quota)
        func median(_ a: [V]) -> V {
            func component(_ i: Int) -> Float { a.map { $0[i] }.sorted()[a.count/2] }
            return V(component(0),component(1),component(2))
        }
        let neutral = mesh.indices.map { i in median(training.map { $0.pose.mesh[i] }) }
        var quality = Array(repeating:Quality(),count:Area.allCases.count)
        for frame in training {
            for i in quality.indices { quality[i].merge(frame.regions[i]) }
        }
        for area in Area.allCases where area != .neck {
            let q = quality[area.rawValue]
            if q.coverage < 0.25 || q.confidence < 0.45 {
                let step: ScanAngle = area == .chin ? .up : .front
                samples.removeSubrange((step.rawValue*Self.quota)...)
                if step == .front { firstYawSign = nil }
                return "Мало данных: \(area.title). Повторите ракурс"
            }
        }
        var worst: Float = 0
        var check = Quality()
        for test in samples.suffix(Self.quota) {
            for q in test.regions.prefix(4) { check.merge(q) }
            var sum: Float = 0
            for i in mesh.indices {
                let d = neutral[i]-test.pose.mesh[i]
                sum += (d*d).sum()
            }
            worst = max(worst,1000*sqrt(sum/Float(mesh.count)))
        }
        guard worst <= 5, check.coverage >= 0.5, check.confidence >= 0.6 else { retry(); return "Сетка сместилась. Повторите проверку анфас" }
        let necks = training.suffix(Self.quota).compactMap { $0.neck }
        let center = necks.count >= 4 ? median(necks) : nil
        let neck = center.flatMap { p in necks.filter { length3($0-p) < 0.008 }.count >= 4 ? p : nil }
        result = FaceProfile(vertices:neutral,pupil:median(training.map { $0.pupil }),sign:m.sign,
                             regions:quality,validationMM:worst,neck:neck)
        return nil
    }
}
