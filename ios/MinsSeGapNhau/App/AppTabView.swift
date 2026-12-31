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

            HistoryPreviewView()
                .tabItem { Label("Lịch sử", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.history)

            ProfileView()
                .tabItem { Label("Chúng mình", systemImage: "person.2") }
                .tag(Tab.couple)
        }
        .tint(AppTheme.burgundy)
    }
}

private struct HistoryPreviewView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Lịch sử của chúng mình",
                systemImage: "clock.arrow.circlepath",
                description: Text("Các lần đổi ngày gặp lại và ngày bắt đầu yêu sẽ xuất hiện sau khi kết nối dữ liệu chung.")
            )
            .navigationTitle("Lịch sử")
            .background(AppTheme.ivory)
        }
    }
}

