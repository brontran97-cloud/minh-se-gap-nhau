import SwiftUI

struct AppRootView: View {
    @EnvironmentObject private var backend: CloudflareBackend
    @EnvironmentObject private var linkRouter: AppLinkRouter

    var body: some View {
        ZStack {
            if !backend.isConfigured {
                AppTabView()
            } else {
                switch backend.state {
                case .localOnly, .signedOut:
                    AuthenticationView()
                case .passwordRecovery:
                    PasswordRecoveryView()
                case .loading:
                    loadingView
                case .signedIn:
                    if linkRouter.pendingInvitationToken != nil {
                        NavigationStack {
                            PairingView()
                        }
                    } else {
                        AppTabView()
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: backend.state)
    }

    private var loadingView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(AppTheme.burgundy)
            Text("Đang kiểm tra phiên đăng nhập…")
                .font(AppTypography.secondary)
                .foregroundStyle(AppTheme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.ivory.ignoresSafeArea())
    }
}
