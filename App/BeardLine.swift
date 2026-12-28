import SwiftUI
@main struct BeardLine: App {
    @StateObject var camera = Camera()
    @Environment(\.scenePhase) var phase
    @State var fit = false
    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .top) {
                CameraView(camera: camera).ignoresSafeArea()
                if !camera.status.isEmpty { Text(camera.status).padding().glassEffect() }
            }
            .safeAreaInset(edge: .bottom) {
                Button("Подогнать",systemImage: "slider.horizontal.3") { fit = true }.buttonStyle(.glass)
            }
            .sheet(isPresented: $fit) { Adjustment(camera: camera,source: camera.mask) }
            .onChange(of: phase, initial: true) { _, value in
                if value == .active { camera.start() } else { camera.stop() }
            }
        }
    }
}
