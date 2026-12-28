import SwiftUI
struct Welcome: View {
    var begin: ()->Void
    var body: some View {
        VStack(alignment:.leading,spacing:24) {
            Spacer()
            Text("BeardLine").font(.largeTitle.bold())
            Text("Поставьте iPhone на уровне глаз. Посмотрите прямо и расслабьте челюсть. Разрешите доступ к камере.")
            Label("Мятным отмечено, что оставить. Красная штриховка показывает, где сбрить.",systemImage:"person.crop.square")
            Label("Пунктир у шеи и ушей приблизительный. Проверьте его в зеркале.",systemImage:"line.diagonal")
            Label("Сетка лица и снимки хранятся только в приложении. Голос обрабатывается на iPhone.",systemImage:"lock")
            Spacer()
            Button("Включить камеру",systemImage:"camera",action:begin)
                .buttonStyle(.glassProminent).controlSize(.large).frame(maxWidth:.infinity)
        }.padding(24)
    }
}
struct Preferences: View {
    @ObservedObject var camera: Camera
    @ObservedObject var library: Library
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    var body: some View {
        NavigationStack {
            Form {
                Section("Калибровка") {
                    Text("Посмотрите прямо, расслабьте лицо и закройте рот. После калибровки слегка поверните голову и проверьте пунктир сбоку.")
                    Button("Запомнить нейтральную позу") {
                        camera.calibrate()
                        dismiss()
                    }.disabled(!camera.status.isEmpty)
                    Toggle("Отразить маску по горизонтали",isOn:$camera.reverseOverlay)
                        .onChange(of:camera.reverseOverlay) { _, value in library.data.reverseOverlay = value }
                    Text("Если маска уходит в противоположную сторону при движении, переключите отражение. Пунктир показывает примерную границу вне сетки лица.")
                    LabeledContent("Глубина шеи",value:"\(Int((library.data.depth*1000).rounded())) мм")
                    Slider(value:$library.data.depth,in: -0.02...0.02,step:0.001)
                        .accessibilityLabel("Глубина шеи")
                        .onChange(of:library.data.depth) { _, v in camera.neckDepth = v }
                }
                Section("Без рук") {
                    Toggle("Управление мимикой",isOn:$camera.gestures)
                    if camera.gestures {
                        Text("Долго моргните, чтобы перейти дальше. Поднимите брови, чтобы вернуться.")
                        LabeledContent("Чувствительность") {
                            Slider(value:$camera.sensitivity,in:0...1).accessibilityLabel("Чувствительность")
                        }
                    }
                    Text("Для голосового управления нажмите микрофон. Говорите по одной команде с паузами.")
                    Text("Дальше, назад, режим, зум, фото, стоп.")
                    #if canImport(TinyASR)
                    Text("TinyASR · Русский · На устройстве")
                    #else
                    Text("Apple Speech · Русский · На устройстве")
                    #endif
                }
                Section("Диагностика") {
                    Toggle("Сетка, глубина, FPS и речь",isOn:$camera.debug)
                    Text("Зелёные точки показывают, где измерения TrueDepth совпали с сеткой лица. Без подтверждённой глубины разметка скрыта.")
                    Button("Перезапустить камеру") { camera.stop(); camera.start(); dismiss() }
                    Button("Разрешения iPhone") {
                        if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                NavigationLink("TinyASR · GPL-3.0") {
                    ScrollView {
                        Text(license).font(.footnote.monospaced()).textSelection(.enabled).padding()
                    }.navigationTitle("Лицензия")
                }
            }
            .navigationTitle("Настройки").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
        }
        .presentationDetents([.medium,.height(230),.large])
        .onDisappear {
            library.data.gestures = camera.gestures
            library.data.sensitivity = camera.sensitivity
            library.write()
        }
    }
    var license: String {
        guard let url = Bundle.main.url(forResource:"GPL-3.0",withExtension:"txt"),
              let text = try? String(contentsOf:url,encoding:.utf8) else { return "Текст лицензии недоступен" }
        return text
    }
}
