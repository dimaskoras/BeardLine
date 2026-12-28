import SwiftUI
struct Adjustment: View {
    @ObservedObject var camera: Camera
    @State var source: Mask
    @State var fit = Fit()
    @State private var template = -1
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            Form {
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
            .navigationTitle("Подгонка").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
            .onChange(of: fit) { _, value in camera.mask = value.apply(source) }
        }.presentationDetents([.height(230),.medium,.large])
            .presentationBackgroundInteraction(.enabled(upThrough:.medium))
    }
    func row(_ name: String,_ value: Binding<Double>,_ bounds: ClosedRange<Double> = -0.12...0.12,_ step: Double = 0.005) -> some View {
        LabeledContent(name) { Slider(value: value,in: bounds,step: step).accessibilityLabel(name) }
    }
}
