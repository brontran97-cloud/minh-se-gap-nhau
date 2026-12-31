import SwiftUI

@MainActor
@main
struct MinsSeGapNhauApp: App {
    @StateObject private var backend = SupabaseBackend()
    @StateObject private var linkRouter = AppLinkRouter()

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(backend)
                .environmentObject(linkRouter)
                .onOpenURL { url in
                    backend.handleAuthCallback(url)
                    linkRouter.handle(url)
                }
        }
    }
}
