import SwiftUI

@main
struct VisionSpatialApp: App {
    @State private var spatial = SpatialState()
    @State private var motion = MotionEngine()
    @State private var camera = CameraController()
    @State private var hand = HandInputController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            SpatialRootView()
                .environment(spatial)
                .environment(motion)
                .environment(camera)
                .environment(hand)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                motion.start()
            } else if phase == .background {
                motion.stop()
            }
        }
    }
}
