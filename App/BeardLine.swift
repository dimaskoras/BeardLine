import SwiftUI
@main struct BeardLine: App {
    @StateObject var camera = Camera()
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .top) {
                CameraView(camera: camera).ignoresSafeArea()
                if !camera.status.isEmpty { Text(camera.status).padding().glassEffect() }
            }
            .onChange(of: phase, initial: true) { _, value in
                if value == .active { camera.start() } else { camera.stop() }
            }
        }
    }
}
