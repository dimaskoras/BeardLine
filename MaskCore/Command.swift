import Foundation
enum Command: String, CaseIterable {
    case next = "дальше", back = "назад", mode = "режим", zoom = "зум", photo = "фото", stop = "стоп"
    static func match(_ text: String) -> Command? {
        let token = text.lowercased().trimmingCharacters(in:CharacterSet.letters.inverted)
        guard (3...8).contains(token.count), token.allSatisfy({ $0.isLetter }) else { return nil }
        if let exact = Command(rawValue:token) { return exact }
        if ["зумм","зум","зун","зумь"].contains(token) { return .zoom }
        let found = allCases.filter { cmd in
            let a = Array(cmd.rawValue), b = Array(token)
            guard a.count > 3,a.first == b.first else { return false }
            var row = Array(0...b.count)
            for (i,x) in a.enumerated() {
                var next = [i+1]
                for (j,y) in b.enumerated() { next.append(min(row[j+1]+1,next[j]+1,row[j]+(x == y ? 0 : 1))) }
                row = next
            }
            return row[b.count] <= 1
        }
        return found.count == 1 ? found.first : nil
    }
}
struct GestureGate {
    private var held: Double?
    private var locked = false
    mutating func update(blink: Float,brow: Float,sensitivity: Float,time: Double) -> Command? {
        let threshold = 0.85 - 0.42*sensitivity
        if blink < 0.28 && brow < 0.28 { held = nil; locked = false; return nil }
        guard !locked else { return nil }
        if blink >= threshold {
            if held == nil { held = time }
            if time-(held ?? time) >= 0.85-0.45*Double(sensitivity) { locked = true; return .next }
        } else {
            held = nil
            if brow >= threshold { locked = true; return .back }
        }
        return nil
    }
}
