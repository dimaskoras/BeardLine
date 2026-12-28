import SwiftUI
@main struct BeardLine: App {
    @StateObject var voice = Voice()
    @StateObject var camera = Camera()
    @Environment(\.scenePhase) var phase
    @State var fit = false
    @StateObject var library = Library()
    @State var collection = false
    @State var capture: Capture?
    @State var pending = false
    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .top) {
                CameraView(camera: camera).ignoresSafeArea()
                VStack {
                    Picker("Режим",selection:$camera.mode) {
                        ForEach(Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.menu).glassEffect()
                    Text(camera.status.isEmpty ? camera.hint : camera.status).padding(8).glassEffect()
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack {
                    HStack {
                        Button("Назад",systemImage:"chevron.left") { camera.act(.back) }
                        Button("Голос",systemImage:voice.listening ? "mic.fill" : "mic.slash") {
                            if voice.listening { voice.stop() } else { voice.begin { camera.act($0,handsFree:true) } }
                        }
                        Button("Дальше",systemImage:"chevron.right") { camera.act(.next) }
                    }.buttonStyle(.glassProminent).controlSize(.large)
                    HStack {
                    Button("Маски",systemImage:"tray") { collection = true }
                    Button("Подогнать",systemImage:"slider.horizontal.3") { fit = true }
                    Button("Рисовать",systemImage:"pencil") { capture = Capture(camera) }.disabled(!camera.status.isEmpty)
                    }.buttonStyle(.glass)
                }
            }
            .sheet(isPresented:$camera.comparing) { Comparison(camera:camera) }
            .onAppear { camera.mask = library.data.current; camera.neckDepth = library.data.depth }
            .onChange(of:camera.mask) { _, m in library.data.current = m; library.write() }
            .sheet(isPresented:$collection,onDismiss:{ if pending { pending = false; fit = true } }) {
                CollectionView(library:library,camera:camera) { pending = true; collection = false }
            }
            .fullScreenCover(item:$capture) { shot in
                Studio(frame:shot,save:{ camera.mask = $0 },mask:camera.mask)
            }
            .alert("Библиотека",isPresented:Binding(get:{ !library.error.isEmpty },set:{ if !$0 { library.error = "" } })) {
                Button("Закрыть") {}
            } message: { Text(library.error) }
            .sheet(isPresented: $fit) { Adjustment(camera: camera,source: camera.mask) }
            .onChange(of: phase, initial: true) { _, value in
                if value == .active { camera.start() } else { camera.stop(); voice.stop() }
            }
        }
    }
}
