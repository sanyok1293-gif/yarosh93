import SwiftUI

@main
struct MediLingoApp: App {
    @StateObject private var engine = ListeningEngine.shared

    var body: some Scene {
        WindowGroup {
            HomeView(engine: engine)
                .preferredColorScheme(.dark)
        }
    }
}
