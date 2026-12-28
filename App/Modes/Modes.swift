import SwiftUI
import ARKit
enum Mode: String, CaseIterable {
    case outline = "Оставить", shave = "Разметка", zones = "По зонам", symmetry = "Симметрия", chin = "Подбородок", images = "До и после"
}
extension Camera {
    var hint: String {
        switch mode {
        case .zones:
            let z = mask.zones[zone % mask.zones.count]
            return "\(z.type.title) · \(z.mm.formatted()) мм"
        case .shave: return mask.name
        case .symmetry: return mask.symmetric ? "Розовая ось симметрии" : "Розовый контур отражён от центра"
        case .images: return before == nil ? "Снимок до" : "Снимок после"
        case .chin: return "Подбородок ×1,7"
        default: return mask.name
        }
    }
    func act(_ command: Command, handsFree: Bool = false) {
        let now = CACurrentMediaTime()
        if handsFree {
            guard !editing, now-lastAction > 1.4 || command == .stop else { return }
            lastAction = now
        }
        switch command {
        case .next,.back:
            let step = command == .next ? 1 : -1
            if mode == .zones { zone = (zone+mask.zones.count+step)%mask.zones.count }
            else if mode == .images { if command == .next { takePhoto() } else { comparing = before != nil } }
            else {
                let all = Mask.styles
                let i = all.firstIndex { $0.name == mask.name } ?? 0
                mask = all[(i+all.count+step)%all.count]
            }
        case .mode:
            let all = Mode.allCases
            mode = all[((all.firstIndex(of:mode) ?? 0)+1)%all.count]
        case .zoom: mode = mode == .chin ? .outline : .chin
        case .photo: takePhoto()
        case .stop: mode = .outline; gestures = false
        }
    }
    func takePhoto() {
        guard stable >= 5 else { return }
        let picture = view.snapshot()
        do {
            let first = before == nil
            let url = Library.folder.appending(path:first ? "before.jpg" : "after.jpg")
            guard let data = picture.jpegData(compressionQuality:0.94) else { throw Problem("Не удалось снять фото") }
            try data.write(to:url,options:[.atomic,.completeFileProtection])
            if first { before = picture; mode = .images }
            else { after = picture; comparing = true }
        } catch { photoError = error.localizedDescription }
    }
    func clearPhotos() {
        do {
            for name in ["before.jpg","after.jpg"] {
                let url = Library.folder.appending(path:name)
                if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }
            }
            before = nil; after = nil
        } catch { photoError = error.localizedDescription }
    }
}
struct Comparison: View {
    @ObservedObject var camera: Camera
    @Environment(\.dismiss) var dismiss
    @State private var delete = false
    var body: some View {
        NavigationStack {
            VStack {
                if let before = camera.before { Text("До"); Image(uiImage:before).resizable().scaledToFit() }
                if let after = camera.after { Text("После"); Image(uiImage:after).resizable().scaledToFit() }
            }
            .navigationTitle("До и после").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Закрыть") { dismiss() } }
                ToolbarItem(placement:.primaryAction) { Button("Удалить",systemImage:"trash",role:.destructive) { delete = true } }
            }
            .confirmationDialog("Удалить снимки?",isPresented:$delete) {
                Button("Удалить снимки",role:.destructive) { camera.clearPhotos(); dismiss() }
            }
        }
    }
}
