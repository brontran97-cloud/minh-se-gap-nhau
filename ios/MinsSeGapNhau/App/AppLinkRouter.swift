import Combine
import Foundation

@MainActor
final class AppLinkRouter: ObservableObject {
    @Published private(set) var pendingInvitationToken: String?

    func handle(_ url: URL) {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme == "minhsegapnhau",
            components.host == "pair",
            components.user == nil,
            components.password == nil,
            components.port == nil,
            components.path.isEmpty,
            components.fragment == nil,
            let queryItems = components.queryItems,
            queryItems.count == 1,
            queryItems[0].name == "token",
            let token = queryItems[0].value,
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
