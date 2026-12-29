import SwiftUI
struct Adjustment: View {
    @ObservedObject var camera: Camera
    @State var source: Mask
    @State var fit = Fit()
    @State private var micro = false
    @State private var template = -1
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            Form {
                if micro {
                    PixelControls(camera:camera)
                } else {
                    Picker("Шаблон",selection:$template) {
                        Text("Текущая маска").tag(-1)
                        ForEach(Mask.styles.indices,id: \.self) { i in Text(Mask.styles[i].name).tag(i) }
                    }.onChange(of:template) { _, index in
                        guard Mask.styles.indices.contains(index) else { return }
                        source = Mask.styles[index]
                        fit = Fit()
                        camera.mask = source
                        template = -1
                    }
                    Text(source.name).foregroundStyle(.secondary)
                    row("Щёки",$fit.cheeks)
                    row("Шея",$fit.neck)
                    row("Усы",$fit.lip)
                    row("Бакенбарды",$fit.side)
                    row(fit.length == 0 ? "Длина по зонам" : "Длина \(Int(fit.length)) мм",$fit.length,0...30,1)
                }
            }
            .navigationTitle("Подгонка").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    Button(micro ? "Форма" : "Пиксели") { micro.toggle() }
                }
                ToolbarItem(placement:.confirmationAction) { Button("Готово") { dismiss() } }
            }
            .onChange(of: fit) { _, value in camera.mask = value.apply(source) }
        }.presentationDetents([.height(230),.medium,.large])
            .presentationBackgroundInteraction(.enabled(upThrough:.medium))
    }
    func row(_ name: String,_ value: Binding<Double>,_ bounds: ClosedRange<Double> = -0.12...0.12,_ step: Double = 0.005) -> some View {
        LabeledContent(name) { Slider(value: value,in: bounds,step: step).accessibilityLabel(name) }
    }
}

struct PixelControls: View {
    @ObservedObject var camera: Camera
    @State private var fit = PixelFit()
    @State private var side = 0
    @State private var before = false
    private var key: WritableKeyPath<PixelFit,SIMD2<Int>> {
        switch side {
        case 1: return \.left
        case 2: return \.right
        default: return \.common
        }
    }
    func axis(_ i: Int) -> Binding<Int> {
        Binding(get:{ fit[keyPath:key][i] },set:{ fit[keyPath:key][i] = $0 })
    }
    var body: some View {
        Section {
            Picker("Область",selection:$side) {
                Text("Всё").tag(0)
                Text("Слева").tag(1)
                Text("Справа").tag(2)
            }.pickerStyle(.segmented)
            Stepper("X   \(fit[keyPath:key].x) px",value:axis(0),in:-100...100)
            Stepper("Y   \(fit[keyPath:key].y) px",value:axis(1),in:-100...100)
            Toggle("До подгонки",isOn:$before)
            Button("Сбросить все смещения") { fit = PixelFit(); before = false }
        } footer: {
            Text("Удерживайте плюс или минус для повтора. +X вправо, +Y вниз. Шаг равен одному физическому пикселю экрана и не определяет точность датчика.")
        }
        .onAppear { fit = camera.profile?.fit ?? PixelFit() }
        .onChange(of:fit) { _, value in
            before = false
            camera.previewFit = value
        }
        .onChange(of:before) { _, value in camera.previewFit = value ? PixelFit() : fit }
        .onDisappear {
            camera.previewFit = nil
            camera.saveFit(fit)
        }
    }
}
