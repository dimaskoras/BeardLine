import SwiftUI
import ARKit

extension Camera {
    static var traceRoot: URL { Library.folder.appending(path:"Diagnostics",directoryHint:.isDirectory) }

    func loadTraces() {
        let files = (try? FileManager.default.contentsOfDirectory(at:Self.traceRoot,includingPropertiesForKeys:nil)) ?? []
        traces = files.filter { $0.pathExtension == "zip" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        if trace == nil && !packing {
            for file in files where file.lastPathComponent.hasPrefix("Session-") && file.pathExtension.isEmpty {
                try? FileManager.default.removeItem(at:file)
            }
        }
    }

    func startTrace() {
        guard trace == nil, !packing, !frozen, timer != nil, active else {
            photoError = "Для записи откройте живую камеру"
            return
        }
        do {
            let fm = FileManager.default
            var root = Self.traceRoot
            try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try root.setResourceValues(flags)
            let capacity = try root.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity
            if let capacity, capacity < 1_500_000_000 {
                throw Problem("Для записи и упаковки освободите 1,5 ГБ")
            }
            let date = DateFormatter()
            date.locale = Locale(identifier:"en_US_POSIX")
            date.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let name = "Session-"+date.string(from:Date())+"-"+String(UUID().uuidString.prefix(6))
            let folder = root.appending(path:String(name),directoryHint:.isDirectory)
            try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.protectionKey:FileProtectionType.complete])
            trace = TraceWriter(folder:folder)
            debug = true
            traceStart = Date()
            traceNote = ""
            let session = trace
            DispatchQueue.main.asyncAfter(deadline:.now()+Double(TraceClock.duration)) { [weak self,weak session] in
                if let session, self?.trace === session { self?.finishTrace() }
            }
        } catch { photoError = "Запись не началась. "+error.localizedDescription }
    }

    func finishTrace() {
        guard let session = trace else { return }
        packing = true
        trace = nil
        let task = UIApplication.shared.beginBackgroundTask(withName:"Сохранить диагностику",expirationHandler:nil)
        session.finish { result in
            try? FileManager.default.removeItem(at:session.folder)
            DispatchQueue.main.async {
                self.packing = false
                self.loadTraces()
                switch result {
                case .success(let output):
                    self.traceNote = output.url.lastPathComponent
                    if output.incomplete {
                        self.photoError = "ZIP сохранён, но данные неполные. "+output.summary
                    }
                case .failure(let error):
                    self.photoError = "Не удалось сохранить диагностику. "+error.localizedDescription
                }
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
            }
        }
    }

    func removeTrace(_ url: URL) {
        guard traces.contains(url) else { return }
        do {
            try FileManager.default.removeItem(at:url)
            try? FileManager.default.removeItem(at:url.deletingPathExtension().appendingPathExtension("txt"))
            if traceNote == url.lastPathComponent { traceNote = "" }
            loadTraces()
        } catch { photoError = "Не удалось удалить запись" }
    }
}

struct TraceControls: View {
    @ObservedObject var camera: Camera
    var body: some View {
        if camera.trace != nil {
            Button { camera.finishTrace() } label: {
                HStack(spacing:6) {
                    Image(systemName:"stop.circle.fill")
                    Text("Стоп")
                    Text(camera.traceStart,style:.timer).monospacedDigit().fixedSize()
                }
            }.buttonStyle(.glassProminent).tint(.red).controlSize(.large)
        } else if camera.packing {
            ProgressView("Сохраняю ZIP").padding(8).glassEffect()
        } else if let url = camera.traces.first, camera.traceNote == url.lastPathComponent {
            ShareLink(item:url) { Label("Поделиться ZIP",systemImage:"square.and.arrow.up") }
                .buttonStyle(.glass).controlSize(.large)
        }
    }
}

struct TraceSettings: View {
    @ObservedObject var camera: Camera
    @Environment(\.dismiss) private var dismiss
    @State private var removing: URL?
    @State private var copied: URL?
    var body: some View {
        Section {
            if camera.trace != nil || camera.packing {
                TraceControls(camera:camera)
            } else {
                Button("Начать запись",systemImage:"record.circle") {
                    camera.startTrace()
                    if camera.trace != nil { dismiss() }
                }.disabled(camera.frozen || !camera.active)
            }
            ForEach(camera.traces,id:\.self) { url in
                HStack {
                    ShareLink(item:url) {
                        Label(url.deletingPathExtension().lastPathComponent
                            .replacingOccurrences(of:"Session-",with:"").replacingOccurrences(of:"_",with:"  "),
                              systemImage:"square.and.arrow.up")
                            .font(.subheadline.monospacedDigit())
                    }
                    Spacer()
                    Button("Копировать журнал",systemImage:copied == url ? "checkmark" : "doc.on.doc") {
                        let file = url.deletingPathExtension().appendingPathExtension("txt")
                        guard let text = try? String(contentsOf:file,encoding:.utf8) else {
                            camera.photoError = "Журнал доступен в ZIP"
                            return
                        }
                        UIPasteboard.general.setItems([["public.utf8-plain-text":text]],
                            options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(300)])
                        copied = url
                    }.labelStyle(.iconOnly).frame(minWidth:44,minHeight:44)
                    Button("Удалить запись",systemImage:"trash",role:.destructive) {
                        removing = url
                    }.labelStyle(.iconOnly).frame(minWidth:44,minHeight:44)
                }.buttonStyle(.borderless)
            }
        } header: {
            Text("Запись диагностики")
        } footer: {
            Text("До 20 секунд без звука. ZIP содержит видео лица, глубину TrueDepth, сетку и журнал кадров. Архив хранится на iPhone до удаления. Передавайте его только тем, кому доверяете.")
        }
        .onAppear { camera.loadTraces() }
        .confirmationDialog("Удалить запись с iPhone?",isPresented:Binding(get:{ removing != nil },set:{ if !$0 { removing = nil } }),presenting:removing) { url in
            Button("Удалить",role:.destructive) { camera.removeTrace(url) }
        }
    }
}
