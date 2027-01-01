import SwiftUI

struct AppTabView: View {
    private enum Tab: Hashable {
        case home
        case moments
        case anniversaries
        case history
        case couple
    }

    @State private var selection: Tab = .home

    var body: some View {
        TabView(selection: $selection) {
            CountdownView()
                .tabItem { Label("Nhà", systemImage: "house") }
                .tag(Tab.home)

            MomentsView()
                .tabItem { Label("Khoảnh khắc", systemImage: "camera") }
                .tag(Tab.moments)

            RelationshipMilestonesView()
                .tabItem { Label("Kỷ niệm", systemImage: "calendar.badge.heart") }
                .tag(Tab.anniversaries)

            SharedHistoryView()
                .tabItem { Label("Lịch sử", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.history)

            ProfileView()
                .tabItem { Label("Chúng mình", systemImage: "person.2") }
                .tag(Tab.couple)
        }
        .tint(AppTheme.burgundy)
    }
}


