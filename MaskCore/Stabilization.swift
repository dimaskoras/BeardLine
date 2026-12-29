import Foundation

func length3(_ v: V) -> Float { (v*v).sum().squareRoot() }
typealias Rotation = SIMD4<Float>

struct TrackedPose {
    var position: V
    var rotation: Rotation
    var mesh: [V]
    var time: Double

    func movement(from old: Self) -> Float {
        let chord = min(((rotation-old.rotation)*(rotation-old.rotation)).sum(),
                        ((rotation+old.rotation)*(rotation+old.rotation)).sum())
        return length3(position-old.position) + 0.16 * sqrt(chord)
    }
}

struct Stabilizer {
    private(set) var pose: TrackedPose?
    private(set) var innovation: Float?
    mutating func update(_ raw: TrackedPose) -> TrackedPose {
        guard var old = pose, raw.time > old.time, raw.time-old.time < 0.16,
              raw.mesh.count == old.mesh.count else {
            pose = raw
            innovation = nil
            return raw
        }
        let dt = Float(raw.time-old.time)
        let change = raw.movement(from:old)
        innovation = change
        func gain(_ d: Float) -> Float {
            let motion = max(0,d-0.0015)
            let speed = min(1,motion/max(0.001,dt*0.14))
            return 1-exp(-dt*(13+235*speed))
        }
        let a = gain(change)
        old.position += (raw.position-old.position)*a
        let q = (raw.rotation*old.rotation).sum() < 0 ? -raw.rotation : raw.rotation
        let mixed = old.rotation+(q-old.rotation)*a
        old.rotation = mixed/sqrt((mixed*mixed).sum())
        let base = gain(0)
        for i in old.mesh.indices {
            let d = raw.mesh[i]-old.mesh[i]
            let d2 = (d*d).sum()
            old.mesh[i] += d*(d2 <= 0.00000225 ? base : gain(sqrt(d2)))
        }
        old.time = raw.time
        pose = old
        return old
    }
}

// Absolute depth residuals only. Never feed an already corrected pose back.
struct AxialCorrection {
    private var window = [Float]()
    private(set) var offset: Float = 0
    mutating func measure(_ values: [Float]) {
        let v = values.sorted()
        guard v.count >= 8, v[v.count*3/4]-v[v.count/4] < 0.004,
              abs(v[v.count/2]) < 0.008 else { self = Self(); return }
        window.append(v[v.count/2])
        if window.count > 8 { window.removeFirst() }
        guard window.count == 8, window.max()! - window.min()! < 0.002 else { offset = 0; return }
        let median = window.sorted()[4]
        offset = abs(median) < 0.0007 ? 0 : min(0.003,max(-0.003,median))
    }
}

struct PixelFit: Codable, Equatable {
    var common = SIMD2<Int>(repeating:0)
    var left = SIMD2<Int>(repeating:0)
    var right = SIMD2<Int>(repeating:0)
    var valid: Bool {
        [common,left,right].allSatisfy { (-100...100).contains($0.x) && (-100...100).contains($0.y) }
    }
    // X/Y are final display axes. Side weights travel with the rotated face.
    func apply(_ p: CGPoint, side: Float, scale: CGFloat, zoom: CGFloat) -> CGPoint {
        let t = CGFloat(min(1,max(0,0.5+side/0.04)))
        let w = t*t*(3-2*t)
        func delta(_ a: Int,_ b: Int,_ c: Int) -> CGFloat {
            (CGFloat(a)+CGFloat(b)*(1-w)+CGFloat(c)*w)/(scale*zoom)
        }
        return CGPoint(x:p.x+delta(common.x,left.x,right.x), y:p.y+delta(common.y,left.y,right.y))
    }
}
