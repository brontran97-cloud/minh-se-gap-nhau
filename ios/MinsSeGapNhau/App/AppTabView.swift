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

            CoupleProfilePreviewView()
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

private struct CoupleProfilePreviewView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                HStack(spacing: -12) {
                    avatar("B", color: AppTheme.burgundy)
                    avatar("M", color: AppTheme.dustyRose)
                }
                .padding(.top, 28)

                Text("Không gian của hai người")
                    .font(.system(size: 23, weight: .regular, design: .serif))
                    .foregroundStyle(AppTheme.charcoal)

                Text("Hồ sơ, mã mời và ảnh đại diện sẽ được đồng bộ sau khi ghép đôi.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Label("Chỉ hai thành viên", systemImage: "lock.shield")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.burgundy)
                    .padding(.top, 8)

                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.ivory.ignoresSafeArea())
            .navigationTitle("Chúng mình")
        }
    }

    private func avatar(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 27, weight: .medium, design: .serif))
            .foregroundStyle(.white)
            .frame(width: 84, height: 84)
            .background(color, in: Circle())
            .overlay(Circle().stroke(AppTheme.paper, lineWidth: 4))
    }
}
