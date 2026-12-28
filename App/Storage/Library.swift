import SwiftUI

struct Record: Codable, Identifiable {
    var id = UUID()
    var mask: Mask
    var star = false
}
struct Archive: Codable {
    var list = [Record]()
    var current = Mask.basic
    var depth: Float = 0
    var reverseOverlay: Bool?
    var intro = false
    var gestures = false
    var sensitivity: Float = 0.5
}
final class Library: ObservableObject {
    static let folder = URL.applicationSupportDirectory.appending(path:"BeardLine")
    private var url: URL { Self.folder.appending(path:"library.json") }
    @Published var data = Archive()
    @Published var error = ""
    private var blocked = false
    init() {
        do {
            try FileManager.default.createDirectory(at: Self.folder,withIntermediateDirectories:true)
            var folder = Self.folder
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            if FileManager.default.fileExists(atPath:url.path) {
                let saved = try JSONDecoder().decode(Archive.self,from:Data(contentsOf:url))
                try saved.current.validate()
                for item in saved.list { try item.mask.validate() }
                data = saved
                if saved.current == Mask(name:"Короткая",zones:[Mask.oldShort]) {
                    data.current = .basic
                }
            }
        } catch { blocked = true; self.error = "Не удалось открыть библиотеку. Исходный файл сохранён. " + error.localizedDescription }
    }
    func write() {
        guard !blocked else { error = "Библиотека повреждена. Экспортируйте маску отдельно"; return }
        do { try JSONEncoder().encode(data).write(to:url,options:[.atomic,.completeFileProtection]) }
        catch { self.error = "Не удалось сохранить. " + error.localizedDescription }
    }
    func save(_ m: Mask) {
        data.list.insert(Record(mask:m),at:0)
        write()
    }
}
