import SwiftUI

@MainActor
@main
struct MinsSeGapNhauApp: App {
    @StateObject private var backend = CloudflareBackend()
    @StateObject private var linkRouter = AppLinkRouter()

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(backend)
                .environmentObject(linkRouter)
                .onOpenURL { url in
                    if url.host == "auth-callback" { backend.handleAuthCallback(url) }
                    linkRouter.handle(url)
                }
        }
    }
}
