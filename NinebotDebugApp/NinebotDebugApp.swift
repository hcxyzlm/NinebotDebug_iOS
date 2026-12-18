import SwiftUI

@main
struct NinebotDebugApp: App {
    @StateObject private var session = VehicleSessionViewModel()

    var body: some Scene {
        WindowGroup {
            SplashContainerView()
                .environmentObject(session)
                .preferredColorScheme(.dark)
        }
    }
}
