import Combine
import Foundation

@MainActor
final class AppLinkRouter: ObservableObject {
    @Published private(set) var pendingInvitationToken: String?

    func handle(_ url: URL) {
        guard
            url.scheme == "minhsegapnhau",
            url.host == "pair",
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let token = components.queryItems?.first(where: { $0.name == "token" })?.value,
            PairingTokenCodec.isValid(token)
        else {
            return
        }

        pendingInvitationToken = token
    }

    func clearPendingInvitation() {
        pendingInvitationToken = nil
    }
}
