import SwiftUI
@main struct BeardLine: App {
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
                if !camera.status.isEmpty { Text(camera.status).padding().glassEffect() }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button("Маски",systemImage:"tray") { collection = true }
                    Button("Подогнать",systemImage:"slider.horizontal.3") { fit = true }
                    Button("Рисовать",systemImage:"pencil") { capture = Capture(camera) }.disabled(!camera.status.isEmpty)
                }.buttonStyle(.glass)
            }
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
                if value == .active { camera.start() } else { camera.stop() }
            }
        }
    }
}
