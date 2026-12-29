import SwiftUI
@main struct BeardLine: App {
    var body: some Scene { WindowGroup { MirrorView() } }
}
struct MirrorView: View {
    @StateObject private var voice = Voice()
    @StateObject private var camera = Camera()
    @StateObject private var library = Library()
    @Environment(\.scenePhase) private var phase
    @State private var catalog = false
    @State private var fit = false
    @State private var collection = false
    @State private var settings = false
    @State private var capture: Capture?
    @State private var pending = false
    @State private var loaded = false
    private var editing: Bool { settings || catalog || fit || collection || capture != nil || camera.comparing }
    @ViewBuilder private var content: some View {
        if camera.profile != nil && !camera.scanning {
            mirror
        } else {
            VStack(spacing:12) {
                HStack {
                    Button("Библиотека",systemImage:"tray") { collection = true }
                    Spacer()
                    Button("Настройки",systemImage:"gearshape") { settings = true }.labelStyle(.iconOnly)
                }.buttonStyle(.glass).controlSize(.large).padding(.horizontal)
                if camera.scanning {
                    ScanGuide(camera:camera)
                } else {
                    ScrollView {
                        Welcome {
                            library.data.intro = true
                            library.write()
                            camera.calibrate()
                        }
                    }.scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.center)
                }
            }
            .background {
                if camera.scanning { CameraView(camera:camera).ignoresSafeArea() }
            }
        }
    }
    private var sessionView: some View {
        content.onAppear {
            guard !loaded else { return }
            loaded = true
            camera.fitting = library.data.fitting ?? Fitting()
            camera.mask = library.data.current
            camera.neckDepth = library.data.depth
            camera.gestures = library.data.gestures
            camera.sensitivity = library.data.sensitivity
            camera.reverseOverlay = library.data.reverseOverlay ?? false
            if camera.profile != nil && phase == .active { camera.start() }
        }
        .onChange(of:phase) { _, value in handlePhase(value) }
    }
    private func handlePhase(_ value: ScenePhase) {
        if value != .active { camera.finishTrace() }
        guard camera.profile != nil || camera.scanning else { return }
        switch value {
        case .active: camera.start()
        case .background:
            camera.stop()
            voice.stop()
            library.write()
        default: break
        }
    }
    private var guidance: String {
        guard phase == .active, !editing, camera.mode == .steps, camera.spoken,
              !camera.scanning, camera.profile != nil else { return "" }
        if !camera.status.isEmpty || camera.uncertain { return "Точность потеряна. Остановитесь и верните лицо в кадр." }
        return camera.stepPhrase
    }
    private var managedCamera: some View {
        sessionView
        .task(id:guidance) {
            let phrase = guidance
            guard !phrase.isEmpty else { voice.silence(); return }
            let lost = !camera.status.isEmpty || camera.uncertain
            do {
                try await Task.sleep(for:.milliseconds(lost ? 600 : 250))
                for _ in 0..<13 {
                    guard !Task.isCancelled, guidance == phrase else { return }
                    if voice.prompt(phrase,lost:lost) { return }
                    try await Task.sleep(for:.seconds(1))
                }
            } catch { return }
        }
        .onChange(of:camera.scanning) { _, active in if active { voice.stop() } }
        .onChange(of:camera.profile == nil) { _, missing in if missing { voice.stop() } }
        .onChange(of:editing) { _, busy in
            camera.editing = busy
            if busy { camera.finishTrace() }
        }
        .onChange(of:camera.gestures) { _, enabled in library.data.gestures = enabled; library.write() }
        .onChange(of:camera.fitting) { _, value in library.data.fitting = value }
        .task(id:camera.fitting) {
            guard loaded, camera.mode == .tryOn else { return }
            do { try await Task.sleep(for:.milliseconds(350)) } catch { return }
            library.write()
        }
        .onChange(of:camera.mode) { previous, _ in
            if previous == .tryOn { library.write() }
        }
        .onChange(of:camera.mask) { _, m in
            camera.zone = 0
            library.data.current = m
            if !fit { library.write() }
        }
    }
    private var panels: some View {
        managedCamera.sheet(isPresented:$camera.comparing) { Comparison(camera:camera) }
        .sheet(isPresented:$catalog) {
            FittingCatalog(fit:$camera.fitting,records:library.data.list,current:camera.mask)
        }
        .sheet(isPresented:$settings) { Preferences(camera:camera,library:library) }
        .sheet(isPresented:$collection,onDismiss:{ if pending { pending = false; fit = camera.profile != nil && !camera.scanning } }) {
            CollectionView(library:library,camera:camera) { pending = true; collection = false }
        }
    }
    var body: some View {
        panels.fullScreenCover(item:$capture) { shot in
            Studio(frame:shot,save:{ camera.mask = $0 },mask:camera.mask)
        }
        .sheet(isPresented:$fit,onDismiss:{ library.write() }) {
            Adjustment(camera:camera,source:camera.mask)
        }
        .alert("Не удалось выполнить действие",isPresented:Binding(get:{ !error.isEmpty },set:{ if !$0 {
            library.error = ""; voice.error = ""; camera.photoError = ""
        } })) { Button("Закрыть") {} } message: { Text(error) }
    }
    var error: String {
        [voice.error,camera.photoError,library.error].first { !$0.isEmpty } ?? ""
    }
    var mirror: some View {
        ZStack {
            CameraView(camera:camera).ignoresSafeArea()
            VStack(spacing:8) {
                if camera.frozen {
                    Text("Стоп-кадр").font(.headline).padding(10).glassEffect()
                } else {
                    GlassEffectContainer(spacing:12) {
                        HStack(spacing:12) {
                            Button("Библиотека",systemImage:"tray") { collection = true }
                                .labelStyle(.iconOnly).buttonStyle(.glass)
                            Picker("Режим",selection:$camera.mode) {
                                ForEach(Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                            }.pickerStyle(.menu).padding(.horizontal,4).glassEffect()
                            Button("Настройки",systemImage:"gearshape") { settings = true }
                                .labelStyle(.iconOnly).buttonStyle(.glass)
                        }.controlSize(.large)
                    }
                    Label(camera.depthLabel,systemImage:camera.depthReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(camera.depthReady ? Color.mint : Color.yellow)
                        .padding(.horizontal,10).padding(.vertical,4)
                        .background(.black.opacity(0.72),in:Capsule())
                    if camera.denied { PermissionButton() }
                    TraceControls(camera:camera)
                    if camera.debug {
                        Text("\(camera.fps) FPS · \(camera.depthDetails) · \(camera.status.isEmpty ? "Лицо отслеживается" : camera.status) · \(voice.transcript)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.white).shadow(radius:2)
                    }
                }
                Text(camera.status.isEmpty ? (camera.mode == .shave && !camera.guide.isEmpty ? camera.guide : camera.hint) : camera.status)
                    .font(.callout.weight(.semibold)).multilineTextAlignment(.center)
                    .foregroundStyle(.white).shadow(color:.black,radius:2).shadow(color:.black,radius:4).padding(6)
                if camera.mode == .steps {
                    StepGuide(camera:camera)
                } else if camera.status.isEmpty && camera.mode != .images && camera.mode != .tryOn {
                    HStack(spacing:16) {
                        Label("Оставить",systemImage:"square.fill").foregroundStyle(Color.mint)
                        if camera.mode == .shave {
                            Label("Сбрить",systemImage:"line.diagonal").foregroundStyle(Color(red:1,green:0.53,blue:0.45))
                        }
                    }
                    .font(.subheadline.bold())
                    .padding(.horizontal,14).padding(.vertical,7)
                    .background(.black.opacity(0.76),in:Capsule())
                }
                Spacer()
                if camera.mode == .tryOn {
                    FittingBar(camera:camera,catalog:$catalog)
                } else {
                    if camera.mode == .steps && camera.currentStep?.zone != nil {
                        Button(camera.leave ? "Вернуть действие" : "Оставить",systemImage:camera.leave ? "arrow.uturn.backward" : "checkmark") {
                            camera.leave.toggle()
                        }.buttonStyle(.glass).controlSize(.large)
                    }
                    GlassEffectContainer(spacing:12) {
                        HStack(spacing:12) {
                            if camera.mode == .steps {
                                Menu {
                                    Button(camera.automatic ? "Общий вид" : "Автозум",systemImage:"viewfinder") { camera.act(.zoom) }
                                    Button(camera.zoomLocked ? "Снять фиксацию" : "Зафиксировать зум",systemImage:"lock") { camera.zoomLocked.toggle() }
                                        .disabled(!camera.automatic)
                                } label: { Label("Масштаб",systemImage:camera.zoomLocked ? "lock.fill" : "magnifyingglass") }
                                Button("Озвучивать шаги",systemImage:camera.spoken ? "speaker.wave.2.fill" : "speaker.slash") { camera.spoken.toggle() }
                            } else {
                                Button("Подогнать",systemImage:"slider.horizontal.3") { fit = true }
                                Button("Рисовать по кадру",systemImage:"pencil.tip") { capture = Capture(camera) }
                                    .disabled(!camera.status.isEmpty)
                            }
                            if camera.mode == .images {
                                Button("Сравнить",systemImage:"photo.on.rectangle") { camera.comparing = true }
                                    .disabled(camera.before == nil)
                            } else {
                                Button("Назад",systemImage:"chevron.left") { camera.act(.back) }
                            }
                            Button(voice.listening ? "Выключить голос" : "Включить голос",systemImage:voice.listening ? "mic.fill" : "mic.slash") {
                                if voice.listening { voice.stop() } else { voice.begin { camera.act($0,handsFree:true) } }
                            }.tint(voice.listening ? Color.green : Color.primary)
                            Button(camera.mode == .images ? "Снять" : "Дальше",systemImage:camera.mode == .images ? "camera.fill" : "chevron.right") {
                                if camera.mode == .steps && camera.currentStep == nil { camera.mode = .shave }
                                else { camera.act(.next) }
                            }.buttonStyle(.glassProminent)
                        }.labelStyle(.iconOnly).buttonStyle(.glass).controlSize(.large)
                    }
                }
            }.padding(.vertical,6)
        }
    }
}
