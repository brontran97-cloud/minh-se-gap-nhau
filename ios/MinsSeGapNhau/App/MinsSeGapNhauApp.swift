import SwiftUI

@MainActor
@main
struct MinsSeGapNhauApp: App {
    @StateObject private var backend = SupabaseBackend()

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(backend)
        }
    }
}
