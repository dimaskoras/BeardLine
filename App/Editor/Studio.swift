import SwiftUI
import ARKit

struct Capture: Identifiable {
    let id = UUID()
    let surface: Surface
    let vertices: [V]
    let image: UIImage
    let size: CGSize
    let project: (V)->CGPoint
    let depth: Float
    init?(_ camera: Camera) {
        guard let surface = camera.surface,let project = camera.project,camera.stable >= 5 else { return nil }
        self.surface = surface
        self.project = project
        vertices = camera.vertices
        size = camera.view.bounds.size
        depth = camera.neckDepth
        image = camera.view.snapshot()
    }
}
struct Studio: View {
    let frame: Capture
    let save: (Mask)->Void
    @State var mask: Mask
    @State private var history = [Mask]()
    @State private var future = [Mask]()
    @State private var yaw = 0.0
    @State private var model = false
    @State private var drawing = false
    @State private var zone = 0
    @State private var selected: Int?
    @State private var moving = false
    @State private var stroke = [[Double]]()
    @State private var message = ""
    @State private var kind = Kind.beard
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            VStack {
                Picker("Ракурс",selection:$model) {
                    Text("Стоп-кадр").tag(false)
                    Text("Сетка 3D").tag(true)
                }.pickerStyle(.segmented)
                GeometryReader { geo in
                    Canvas { context,size in
                        paint(&context,size)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0).onChanged { drag in
                        change(drag.location,geo.size)
                    }.onEnded { _ in finish() })
                    .clipped()
                }
                if model {
                    Slider(value:$yaw,in: -1.45...1.45).accessibilityLabel("Поворот головы")
                }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.red) }
                tools
            }.padding(.horizontal)
            .navigationTitle("Редактор").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItemGroup(placement:.primaryAction) {
                    Button("Отменить",systemImage:"arrow.uturn.backward") {
                        if let m = history.popLast() { future.append(mask); reset(m) }
                    }.disabled(history.isEmpty)
                    Button("Повторить",systemImage:"arrow.uturn.forward") {
                        if let m = future.popLast() { history.append(mask); reset(m) }
                    }.disabled(future.isEmpty)
                    Button("Готово") {
                        do { try mask.validate(); save(mask); dismiss() }
                        catch { message = error.localizedDescription }
                    }
                }
            }
        }
    }
    @ViewBuilder var tools: some View {
        HStack {
            Toggle("Рисовать",isOn:$drawing).toggleStyle(.button)
            if drawing {
                Picker("Новая зона",selection:$kind) {
                    ForEach(Kind.allCases,id:\.self) { Text($0.title).tag($0) }
                }
            } else {
                Picker("Зона",selection:$zone) {
                    ForEach(mask.zones.indices,id:\.self) { i in Text("\(i+1). "+mask.zones[i].type.title).tag(i) }
                }.onChange(of:zone) { selected = nil }
            }
            Menu {
                Button("Начать с нуля") { remember(); mask.zones = []; zone = 0; drawing = true; selected = nil }
                Button("Удалить зону",role:.destructive) {
                    if mask.zones.indices.contains(zone) { remember(); mask.zones.remove(at:zone); zone = 0; selected = nil; drawing = mask.zones.isEmpty }
                }
                Button("Удалить точку") {
                    if let selected,mask.zones.indices.contains(zone),mask.zones[zone].points.indices.contains(selected) {
                        remember(); mask.zones[zone].points.remove(at:selected); self.selected = nil
                    }
                }.disabled(selected == nil)
            } label: { Label("Изменить",systemImage:"ellipsis.circle").labelStyle(.iconOnly) }
        }
        Toggle("Симметрия",isOn:Binding(get:{ mask.symmetric },set:{ flag in
            remember()
            if flag {
                mask.zones = mask.zones.filter { $0.points.contains { $0[0] > 0 } }.map { z in
                    var r = z
                    r.points = z.points.map { [max(0,$0[0]),$0[1]] }
                    return r
                }
            } else { mask.zones = mask.expanded }
            mask.symmetric = flag
            zone = 0; selected = nil
        }))
        if mask.zones.indices.contains(zone) {
            Stepper("\(mask.zones[zone].mm.formatted()) мм") {
                remember(); mask.zones[zone].mm = min(100,mask.zones[zone].mm+1)
            } onDecrement: {
                remember(); mask.zones[zone].mm = max(0,mask.zones[zone].mm-1)
            }
        }
    }
    func remember() { history.append(mask); future = []; message = "" }
    func reset(_ value: Mask) { mask = value; zone = 0; selected = nil; drawing = mask.zones.isEmpty; message = "" }
    func rect(_ s: CGSize) -> CGRect {
        let k = max(s.width/frame.size.width,s.height/frame.size.height)
        return CGRect(x:(s.width-frame.size.width*k)/2,y:(s.height-frame.size.height*k)/2,width:frame.size.width*k,height:frame.size.height*k)
    }
    func screen(_ v: V,_ s: CGSize) -> CGPoint {
        if model {
            let t = frame.surface
            let x = Double(v.x*t.right)*cos(yaw)+Double(v.z-t.axis)*sin(yaw)
            let scale = min(s.width/0.25,s.height/0.25)
            return CGPoint(x:s.width/2+x*scale,y:s.height/2-Double(v.y-t.eye+t.height*0.55)*scale)
        }
        let p = frame.project(v),r = rect(s)
        return CGPoint(x:r.minX+p.x*r.width/frame.size.width,y:r.minY+p.y*r.height/frame.size.height)
    }
    func point(_ p: [Double],_ s: CGSize) -> CGPoint {
        let a = frame.surface.bind(UV(Float(p[0]),Float(p[1])),neck:frame.depth)
        return screen(a.sample(frame.vertices),s)
    }
    func paint(_ context: inout GraphicsContext,_ s: CGSize) {
        if model {
            var mesh = Path()
            let pts = frame.vertices.map { screen($0,s) }
            let ids = frame.surface.triangles
            for i in stride(from:0,to:ids.count,by:3) {
                mesh.addLines([pts[ids[i]],pts[ids[i+1]],pts[ids[i+2]]])
            }
            context.stroke(mesh,with:.color(.secondary.opacity(0.6)),lineWidth:0.6)
        } else { context.draw(Image(uiImage:frame.image),in:rect(s)) }
        for (i,z) in mask.zones.enumerated() {
            let active = i == zone
            for perimeter in z.perimeters(symmetric:mask.symmetric) {
                var path = Path()
                let ring = frame.surface.ring(perimeter,neck:frame.depth)
                let vertices = ring.samples.map { $0.sample(frame.vertices) }
                path.addLines(vertices.map { screen($0,s) })
                path.closeSubpath()
                context.fill(path,with:.color(.mint.opacity(active ? 0.35 : 0.16)))
                context.stroke(path,with:.color(.mint),lineWidth:2)
            }
            if active && !drawing {
                let pts = z.points.map { point($0,s) }
                for (j,p) in pts.enumerated() {
                    let r: CGFloat = selected == j ? 8 : 5
                    context.fill(Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)),with:.color(.yellow))
                }
            }
        }
        var path = Path()
        path.addLines(stroke.map { point($0,s) })
        context.stroke(path,with:.color(.cyan),lineWidth:3)
    }
    func change(_ p: CGPoint,_ s: CGSize) {
        func distance(_ q: CGPoint) -> CGFloat { hypot(q.x-p.x,q.y-p.y) }
        if !drawing && !moving {
            guard mask.zones.indices.contains(zone) else { return }
            let pts = mask.zones[zone].points
            guard let i = pts.indices.min(by:{distance(point(pts[$0],s)) < distance(point(pts[$1],s))}),
                  distance(point(pts[i],s)) < 30 else { return }
            selected = i; moving = true; remember()
        }
        // Seed from visible vertices and refine on the same surface, including the neck.
        var best = CGFloat.infinity
        var uv = UV.zero
        for i in frame.vertices.indices {
            let u = frame.surface.uv[i]
            if u.y < 0 || abs(u.x) > 1 || (mask.symmetric && u.x < 0) { continue }
            let d = distance(screen(frame.vertices[i],s))
            if d < best { best = d; uv = u }
        }
        for step: Float in [0.16,0.08,0.04,0.02,0.01,0.005] {
            let center = uv
            for x in -2...2 {
                for y in -2...2 {
                    let q = center + UV(Float(x),Float(y))*step
                    guard abs(q.x) <= 1, q.y >= 0,q.y <= 1.6,!mask.symmetric || q.x >= 0 else { continue }
                    let d = distance(point([Double(q.x),Double(q.y)],s))
                    if d < best { best = d; uv = q }
                }
            }
        }
        guard best < 32 else { message = mask.symmetric ? "Рисуйте на своей правой половине лица" : "Рисуйте ближе к лицу"; return }
        message = ""
        let pair = [Double(uv.x),Double(uv.y)]
        if drawing {
            if let last = stroke.last, distance(point(last,s)) < 4 { return }
            stroke.append(pair)
        } else if let selected { mask.zones[zone].points[selected] = pair }
    }
    func finish() {
        moving = false
        guard drawing else { return }
        defer { stroke = [] }
        guard stroke.count >= 8 else { message = "Проведите более длинный контур"; return }
        let n = min(stroke.count,30)
        let pts = (0..<n).map { stroke[$0*(stroke.count-1)/(n-1)] }
        remember()
        mask.zones.append(Zone(type:kind,mm:6,points:pts))
        zone = mask.zones.count-1
        selected = nil
        drawing = false
    }
}
