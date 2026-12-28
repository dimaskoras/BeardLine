import SwiftUI
struct Adjustment: View {
    @ObservedObject var camera: Camera
    @State var source: Mask
    @State var fit = Fit()
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Picker("Шаблон",selection: Binding(get: { source.name }, set: { name in
                    if let m = Mask.styles.first(where: { $0.name == name }) {
                        source = m
                        fit = Fit()
                        camera.mask = m
                    }
                })) {
                    if !Mask.styles.contains(where: { $0.name == source.name }) { Text(source.name).tag(source.name) }
                    ForEach(Mask.styles, id: \.name) { Text($0.name).tag($0.name) }
                }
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
    }
    func row(_ name: String,_ value: Binding<Double>,_ bounds: ClosedRange<Double> = -0.12...0.12,_ step: Double = 0.005) -> some View {
        LabeledContent(name) { Slider(value: value,in: bounds,step: step).accessibilityLabel(name) }
    }
}
