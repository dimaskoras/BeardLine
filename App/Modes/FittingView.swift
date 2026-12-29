import SwiftUI

struct FittingBar: View {
    @ObservedObject var camera: Camera
    @Binding var catalog: Bool
    @State private var tuning = false
    private var look: Look {
        var item = camera.previewLook
        item.hair.source = nil
        return item
    }
    var body: some View {
        if camera.frozen {
            ScrollView(.horizontal) {
                HStack {
                    Button("Исходное лицо") { camera.original = true }
                        .buttonStyle(.glass)
                    ForEach(camera.fitting.comparison) { item in
                        Button(item.mask.name) {
                            camera.fitting.selected = item
                            camera.original = false
                        }.buttonStyle(.glass)
                    }
                }.padding(.horizontal)
            }.scrollIndicators(.hidden)
            HStack {
                Button("К камере",systemImage:"video") { camera.resumeLive() }
                if !camera.original { favorite }
            }.buttonStyle(.glass).controlSize(.large)
        } else {
            HStack {
                Button("Предыдущая форма",systemImage:"chevron.left") { camera.act(.back) }
                Button("Каталог",systemImage:"square.grid.2x2") { catalog = true }
                Button("Цвет и длина",systemImage:"slider.horizontal.3") { tuning = true }
                Button("Сравнить на стоп-кадре",systemImage:"camera") { camera.freeze() }
                Menu {
                    favorite
                    Button("Добавить к сравнению",systemImage:"plus.rectangle.on.rectangle") { camera.pinPreview() }
                    Button("Брить по этой форме",systemImage:"scissors") {
                        camera.mask = camera.fitting.shavingMask
                        camera.mode = .steps
                    }
                } label: { Label("Действия",systemImage:"ellipsis") }
                Button("Следующая форма",systemImage:"chevron.right") { camera.act(.next) }
            }
            .labelStyle(.iconOnly).buttonStyle(.glass).controlSize(.large)
            .sheet(isPresented:$tuning) {
                HairControls(camera:camera,look:$camera.fitting.selected)
                    .presentationDetents([.height(265),.large])
                    .presentationDragIndicator(.visible)
            }
            .onChange(of:tuning) { _, value in camera.editing = value }
        }
    }

    private var favorite: some View {
        let saved = camera.fitting.favorites.contains(look)
        return Button(saved ? "Убрать из избранного" : "Сохранить в избранном",
                      systemImage:saved ? "heart.fill" : "heart") {
            camera.fitting.favorites.removeAll { $0.id == look.id }
            if !saved { camera.fitting.favorites.insert(look,at:0) }
        }
    }
}

struct FittingCatalog: View {
    @Binding var fit: Fitting
    let records: [Record]
    let current: Mask
    @State private var query = ""
    @State private var category = "Все"
    @Environment(\.dismiss) private var dismiss
    private var choices: [Look] {
        let items: [Look]
        switch category {
        case "Избранное": items = fit.favorites
        case "Сравнение": items = fit.comparison
        case "Мои":
            items = [Look(id:"active",category:"Мои",mask:current)] +
                records.map { Look(id:$0.id.uuidString,category:"Мои",mask:$0.mask) }
        default: items = Look.catalog.filter { category == "Все" || category == $0.category }
        }
        return items.filter { query.isEmpty || $0.mask.name.localizedStandardContains(query) }
    }
    var body: some View {
        NavigationStack {
            List {
                Picker("Категория",selection:$category) {
                    ForEach(["Все","Избранное","Мои","Сравнение","Борода","Усы","Щетина","Бакенбарды"],id:\.self) {
                        Text($0).tag($0)
                    }
                }
                Section {
                    if choices.isEmpty { Text("Нет подходящих форм").foregroundStyle(.secondary) }
                    ForEach(choices) { item in
                        Button {
                            fit.selected = item
                            dismiss()
                        } label: {
                            HStack {
                                Sketch(mask:item.mask).frame(width:58,height:54).accessibilityHidden(true)
                                Text(item.mask.name)
                                Spacer()
                                if fit.favorites.contains(where:{ $0.id == item.id }) { Image(systemName:"heart.fill") }
                                if fit.selected == item { Image(systemName:"checkmark") }
                            }
                        }.tint(.primary)
                        .swipeActions {
                            if category == "Сравнение" {
                                Button("Убрать",role:.destructive) {
                                    fit.comparison.removeAll { $0.id == item.id }
                                }.disabled(fit.comparison.count <= 2)
                            } else {
                                Button("Сравнить") { fit.selected = item; fit.pin() }
                            }
                        }
                    }
                } header: {
                    Text("Настоящие волосы за границей формы останутся видны. Для сравнения смахните строку влево. В наборе от двух до четырёх форм.")
                        .textCase(nil)
                }
            }
            .navigationTitle("Примерка")
            .searchable(text:$query,prompt:"Название формы")
            .toolbar { Button("Закрыть") { dismiss() } }
        }
    }
}

struct HairControls: View {
    @ObservedObject var camera: Camera
    @Binding var look: Look
    @Environment(\.dismiss) private var dismiss
    private var color: Binding<Color> {
        Binding(get:{
            let h = camera.previewLook.hair
            return Color(red:h.red,green:h.green,blue:h.blue)
        },set:{ value in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if UIColor(value).getRed(&r,green:&g,blue:&b,alpha:&a) {
                look.hair.source = nil
                look.hair.red = min(1,max(0,Double(r)))
                look.hair.green = min(1,max(0,Double(g)))
                look.hair.blue = min(1,max(0,Double(b)))
            }
        })
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ColorPicker("Цвет",selection:color,supportsOpacity:false)
                    Menu {
                        Button("Вручную") {
                            let current = camera.previewLook.hair
                            look.hair = current
                            look.hair.source = nil
                        }
                        ForEach(ColorSource.allCases,id:\.self) { source in
                            Button(source.rawValue) {
                                var current = camera.previewLook.hair
                                current.source = source
                                look.hair = current
                            }
                        }
                    } label: {
                        LabeledContent("Автоцвет",value:look.hair.source?.rawValue ?? "Выкл.")
                    }
                } footer: {
                    if let source = look.hair.source {
                        Text(camera.colorFound ? "Оттенок обновляется с фронтальной камеры." :
                            (source == .head ? "Покажите линию волос и обе щеки. Пока цвет сохранён." :
                                "Повернитесь прямо и осветите подбородок. Пока цвет сохранён."))
                    }
                }
                percent("Седина",$look.hair.gray)
                percent("Густота",Binding(get:{ look.hair.density },set:{
                    look.hair.density = $0
                    look.hair.zoneDensity.removeAll()
                }))
                length("Все зоны",Binding(get:{ look.mask.zones.first?.mm ?? 0 },set:{ value in
                    for i in look.mask.zones.indices { look.mask.zones[i].mm = value }
                }))
                ForEach(look.mask.zones.indices,id:\.self) { i in
                    Section("\(i+1). \(look.mask.zones[i].type.title)") {
                        length("Длина",$look.mask.zones[i].mm)
                        percent("Густота",Binding(get:{ look.hair.zoneDensity[i] ?? look.hair.density },
                                                  set:{ look.hair.zoneDensity[i] = $0 }))
                    }
                }
                Text("Примерка добавляет волосы. Настоящая борода остаётся видна.")
            }
            .navigationTitle("Волосы").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
        }
    }

    private func percent(_ title: String,_ value: Binding<Double>) -> some View {
        VStack(alignment:.leading) {
            Text("\(title) · \(value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))")
            Slider(value:value,in:0...1,step:0.01) { Text(title) }
        }
    }

    private func length(_ title: String,_ value: Binding<Double>) -> some View {
        VStack(alignment:.leading) {
            Text("\(title) · \(value.wrappedValue.formatted()) мм")
            Slider(value:value,in:0...100,step:0.5) { Text(title) }
        }
    }
}
