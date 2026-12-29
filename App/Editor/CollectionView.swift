import SwiftUI
import UniformTypeIdentifiers

struct JSONFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let text: String
    init(_ value: String) { text = value }
    init(configuration: ReadConfiguration) throws { text = String(decoding:configuration.file.regularFileContents ?? Data(),as:UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:Data(text.utf8)) }
}
struct CollectionView: View {
    @ObservedObject var library: Library
    @ObservedObject var camera: Camera
    var adjust: ()->Void
    @State private var raw = ""
    @State private var message = ""
    @State private var exporting = false
    @State private var importing = false
    @State private var file = JSONFile("")
    @State private var preview: Mask?
    @State private var rename: UUID?
    @State private var title = ""
    @State private var stars = false
    @State private var copied = false
    @Environment(\.dismiss) var dismiss
    func export(_ m: Mask) { file = JSONFile(m.json); exporting = true }
    func load(_ m: Mask) {
        if camera.mode == .tryOn {
            camera.fitting.selected = Look(id:UUID().uuidString,category:"Мои",mask:m)
            dismiss()
        } else { camera.mask = m; adjust() }
    }
    var body: some View {
        TabView {
            Tab("Маски",systemImage:"tray") {
                NavigationStack {
                    List {
                        Section(camera.mask.name) {
                            Button("Сохранить копию",systemImage:"plus") { library.save(camera.mask) }
                            Button("Экспорт JSON",systemImage:"square.and.arrow.up") { export(camera.mask) }
                        }
                        Toggle("Только избранные",isOn:$stars)
                        if library.data.list.filter({ !stars || $0.star }).isEmpty {
                            Text(stars ? "Нет избранных масок" : "Сохраните первую маску выше").foregroundStyle(.secondary)
                        }
                        ForEach(library.data.list) { item in
                            if !stars || item.star { record(item) }
                        }
                    }
                    .navigationTitle("Библиотека")
                    .toolbar { Button("Закрыть") { dismiss() } }
                }
            }
            Tab("По фото",systemImage:"doc.on.clipboard") {
                NavigationStack {
                    Form {
                        Section("Приложите фото анфас и в профиль в ChatGPT или Claude и вставьте промпт") {
                            Button("Скопировать промпт",systemImage:"doc.on.doc") {
                                UIPasteboard.general.string = Mask.prompt
                                copied = true
                            }
                            if copied { Text("Промпт скопирован").foregroundStyle(.secondary) }
                        }
                        Section("Вставьте ответ или откройте JSON") {
                            TextEditor(text:$raw).frame(minHeight:120).autocorrectionDisabled().textInputAutocapitalization(.never)
                            Button("Открыть файл") { importing = true }
                            Button("Предпросмотр") {
                                do { preview = try Mask.parse(raw); message = "" }
                                catch { message = error.localizedDescription }
                            }
                            if !message.isEmpty { Text(message).foregroundStyle(.red) }
                        }
                        if let preview {
                            Section(preview.name) {
                                Sketch(mask:preview).frame(height:180)
                                Button(camera.mode == .tryOn ? "Примерить" : "Подогнать на лице") { load(preview) }
                            }
                        }
                    }
                    .navigationTitle("Импорт")
                    .onChange(of:raw) { preview = nil; message = "" }
                    .toolbar { Button("Закрыть") { dismiss() } }
                }
            }
        }
        .fileExporter(isPresented:$exporting,document:file,contentType:.json,defaultFilename:"BeardLine") {
            if case .failure(let error) = $0 { library.error = error.localizedDescription }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json,.plainText]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) <= 256000 else { throw Problem("Файл больше 256 КБ") }
                raw = try String(contentsOf:url,encoding:.utf8)
            } catch { message = error.localizedDescription }
        }
        .alert("Переименовать",isPresented:Binding(get:{rename != nil},set:{ if !$0 { rename = nil } })) {
            TextField("Название",text:$title)
            Button("Сохранить") {
                if let i = library.data.list.firstIndex(where:{ $0.id == rename }) {
                    library.data.list[i].mask.name = title
                    library.write()
                }
            }.disabled(title.isEmpty)
            Button("Отмена",role:.cancel) {}
        }
    }
    func record(_ r: Record) -> some View {
        HStack {
            Button { load(r.mask) } label: {
                Label(r.mask.name,systemImage:r.star ? "star.fill" : "person.crop.square")
            }
            Spacer()
            Menu {
                Button(r.star ? "Убрать из избранного" : "В избранное") {
                    if let i = library.data.list.firstIndex(where:{ $0.id == r.id }) {
                        library.data.list[i].star.toggle()
                        library.write()
                    }
                }
                Button("Переименовать") { title = r.mask.name; rename = r.id }
                Button("Дублировать") { var m = r.mask; m.name += " (копия)"; library.save(m) }
                Button("Экспорт JSON") { export(r.mask) }
                Button("Удалить",role:.destructive) { library.data.list.removeAll { $0.id == r.id }; library.write() }
            } label: { Label("Действия",systemImage:"ellipsis.circle").labelStyle(.iconOnly) }
        }.buttonStyle(.borderless)
    }
}
struct Sketch: View {
    let mask: Mask
    var body: some View {
        Canvas { context,size in
            for zone in mask.expanded {
                var path = Path()
                path.addLines(zone.points.map { CGPoint(x:(1+$0[0])*size.width/2,y:$0[1]*size.height/1.6) })
                path.closeSubpath()
                context.fill(path,with:.color(.teal.opacity(0.4)))
                context.stroke(path,with:.color(.primary))
            }
        }
    }
}
