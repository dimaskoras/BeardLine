import Foundation

enum ColorSource: String, Codable, CaseIterable {
    case head = "Волосы на голове"
    case beard = "Своя борода"
}

struct HairColor: Equatable {
    let rgb: V
    var light: Float { rgb.x*0.299 + rgb.y*0.587 + rgb.z*0.114 }

    static func pixel(y: UInt8, cb: UInt8, cr: UInt8, video: Bool) -> Self {
        let luma = (Float(y)-(video ? 16 : 0))/(video ? 219 : 255)
        let u = (Float(cb)-128)/(video ? 224 : 255)
        let v = (Float(cr)-128)/(video ? 224 : 255)
        func clamp(_ x: Float) -> Float { min(1,max(0,x)) }
        return Self(rgb:V(clamp(luma+1.402*v),clamp(luma-0.344136*u-0.714136*v),clamp(luma+1.772*u)))
    }

    // Reject skin-like pixels, clipped highlights and isolated dark features.
    static func estimate(samples: [Self], skin: [Self]) -> Self? {
        guard skin.count >= 6, samples.count >= 15 else { return nil }
        let base = skin.sorted { $0.light < $1.light }[skin.count/2]
        guard base.light > 0.095 else { return nil }
        let candidates = samples.filter {
            let contrast = $0.light-base.light
            let neutral = abs($0.rgb.x-$0.rgb.z) < 0.13
            return $0.light < 0.97 && (contrast < -max(0.085,base.light*0.22) ||
                (contrast > 0.13 && neutral) ||
                (length3($0.rgb-base.rgb) > 0.24 && abs(contrast) > 0.09))
        }.sorted { $0.light < $1.light }
        guard candidates.count >= max(10,samples.count/5) else { return nil }
        let mid = candidates[candidates.count/2]
        let group = candidates.filter { length3($0.rgb-mid.rgb) < 0.15 }
        guard group.count >= max(7,candidates.count/3) else { return nil }
        return Self(rgb:group.reduce(V.zero) { $0+$1.rgb }/Float(group.count))
    }

    func smoothed(from old: Self?) -> Self {
        guard let old else { return self }
        if length3(rgb-old.rgb) < 0.022 { return old }
        return Self(rgb:old.rgb*0.78+rgb*0.22)
    }
}

extension HairSettings {
    mutating func apply(_ color: HairColor) {
        red = Double(min(1,max(0,color.rgb.x)))
        green = Double(min(1,max(0,color.rgb.y)))
        blue = Double(min(1,max(0,color.rgb.z)))
    }
}
