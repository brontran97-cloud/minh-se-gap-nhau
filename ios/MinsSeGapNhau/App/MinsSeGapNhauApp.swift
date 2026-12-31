import SwiftUI

@main
struct MinsSeGapNhauApp: App {
    var body: some Scene {
        WindowGroup {
            CountdownView()
                .preferredColorScheme(.light)
        }
    }
}
