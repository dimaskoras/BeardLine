import SwiftUI

struct PermissionButton: View {
    @Environment(\.openURL) var openURL
    var body: some View {
        Button("Разрешить камеру в Настройках") {
            if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
        }.buttonStyle(.glassProminent)
    }
}

struct ScanGuide: View {
    @ObservedObject var camera: Camera
    var body: some View {
        let n = camera.scan.samples.count
        let total = FaceScan.quota*ScanAngle.allCases.count
        VStack {
            VStack(spacing:6) {
                Text(camera.scan.hint).font(.headline)
                ProgressView(value:Double(n),total:Double(total)) {
                    Text("Ракурс \(camera.scan.angle.rawValue+1) из \(ScanAngle.allCases.count) · принято \(n) из \(total)")
                        .font(.caption.monospacedDigit())
                }
                if camera.status != camera.scan.hint {
                    Text(camera.status).font(.callout)
                }
            }.multilineTextAlignment(.center).padding()
                .background(.regularMaterial,in:RoundedRectangle(cornerRadius:20))
            Spacer()
            TraceControls(camera:camera)
            if camera.denied { PermissionButton() }
            ViewThatFits(in:.horizontal) {
                HStack { actions }
                VStack { actions }
            }.buttonStyle(.glass).controlSize(.large)
        }.padding(.horizontal).padding(.bottom)
    }
    @ViewBuilder var actions: some View {
        Button("Повторить ракурс",systemImage:"arrow.clockwise") {
            camera.scan.retry()
            camera.status = camera.scan.hint
            if camera.timer == nil { camera.start() }
        }
        if camera.profile != nil { Button("Отмена") { camera.cancelScan() } }
    }
}

struct QualityMap: View {
    @ObservedObject var camera: Camera
    var body: some View {
        List {
            if let profile = camera.profile {
                Section("Профиль") {
                    rows(profile.regions)
                    Text(String(format:"Проверка сетки, худшее RMS: %.2f мм",profile.validationMM))
                    if profile.neck == nil { Text("Устойчивого измерения шеи нет. Граница приблизительная.") }
                }
            }
            Section("Сейчас") {
                if camera.depthReady {
                    rows(camera.quality)
                } else { Text("Нет данных") }
                Text(camera.depthDetails)
            }
            Section("Обозначения") {
                Label("Отклонение до 12 мм",systemImage:"checkmark.circle")
                Label("Большое отклонение",systemImage:"exclamationmark.triangle")
                Label("Нет данных",systemImage:"minus.circle")
                Text("Покрытие показывает долю измеренных точек. Доверие показывает долю измерений в пределах 12 мм. Для лица сравниваем глубину с сеткой, для шеи показываем разброс по глубине. Пунктир остаётся приблизительным.")
                Text("Дрожание оценивается по различию поз до фильтрации и предыдущей сглаженной позы в покое. Задержка кадра измеряется до обработки разметки.")
            }
        }.navigationTitle("Карта качества")
    }
    @ViewBuilder func rows(_ values: [Quality]) -> some View {
        ForEach(Area.allCases,id:\.rawValue) { area in
            let q = values[area.rawValue]
            if let mm = q.errorMM {
                VStack(alignment:.leading) {
                    Label(area.title,systemImage:mm <= 12 ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(mm <= 12 ? Color.primary : Color.orange)
                    Text(String(format:"%.1f мм · покрытие %.0f%% · доверие %.0f%%",mm,100*q.coverage,100*q.confidence)).font(.footnote)
                }
            } else {
                Label("\(area.title) · нет данных",systemImage:"minus.circle").foregroundStyle(.secondary)
            }
        }
    }
}
