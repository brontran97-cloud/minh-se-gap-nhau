import Combine
import Foundation
import Supabase

@MainActor
final class SupabaseBackend: ObservableObject {
    enum State: Equatable {
        case localOnly
        case loading
        case signedOut
        case passwordRecovery(UUID)
        case signedIn(UUID)
    }

    let client: SupabaseClient?

    @Published private(set) var state: State
    @Published private(set) var isConfigured: Bool

    private var authTask: Task<Void, Never>?

    init(bundle: Bundle = .main) {
        guard let configuration = SupabaseConfiguration.load(from: bundle) else {
            client = nil
            isConfigured = false
            state = .localOnly
            return
        }

        let supabaseClient = SupabaseClient(
            supabaseURL: configuration.projectURL,
            supabaseKey: configuration.publishableKey
        )

        client = supabaseClient
        isConfigured = true
        state = .loading

        authTask = Task { [weak self, supabaseClient] in
            for await (event, session) in supabaseClient.auth.authStateChanges {
                guard let self else { return }

                switch event {
                case .signedOut:
                    self.state = .signedOut
                case .passwordRecovery:
                    if let session, !session.isExpired {
                        self.state = .passwordRecovery(session.user.id)
                    } else {
                        self.state = .signedOut
                    }
                case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                    if let session, !session.isExpired {
                        self.state = .signedIn(session.user.id)
                    } else if event == .initialSession {
                        self.state = .signedOut
                    }
                case .userDeleted, .mfaChallengeVerified:
                    if let session, !session.isExpired {
                        self.state = .signedIn(session.user.id)
                    } else {
                        self.state = .signedOut
                    }
                }
            }
        }
    }

    var currentUserID: UUID? {
        guard case let .signedIn(userID) = state else { return nil }
        return userID
    }

    func signInWithPassword(email: String, password: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard let normalizedEmail = BackendInputValidator.normalizedEmail(email) else {
            throw BackendError.invalidEmail
        }
        guard BackendInputValidator.isValidPassword(password) else {
            throw BackendError.invalidPassword
        }
        _ = try await client.auth.signIn(email: normalizedEmail, password: password)
    }

    func createAccount(email: String, password: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard let normalizedEmail = BackendInputValidator.normalizedEmail(email) else {
            throw BackendError.invalidEmail
        }
        guard BackendInputValidator.isValidPassword(password) else {
            throw BackendError.invalidPassword
        }
        _ = try await client.auth.signUp(
            email: normalizedEmail,
            password: password,
            redirectTo: Self.authCallbackURL
        )
    }

    func sendPasswordReset(to email: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard let normalizedEmail = BackendInputValidator.normalizedEmail(email) else {
            throw BackendError.invalidEmail
        }
        try await client.auth.resetPasswordForEmail(
            normalizedEmail,
            redirectTo: Self.authCallbackURL
        )
    }

    func updatePassword(_ password: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard BackendInputValidator.isValidPassword(password) else {
            throw BackendError.invalidPassword
        }
        _ = try await client.auth.update(user: UserAttributes(password: password))
    }

    func signInWithApple(idToken: String, nonce: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard !idToken.isEmpty, !nonce.isEmpty else {
            throw BackendError.invalidIdentityToken
        }
        _ = try await client.auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(
                provider: .apple,
                idToken: idToken,
                nonce: nonce
            )
        )
    }

    func signInWithGoogle() async throws {
        guard let client else { throw BackendError.notConfigured }
        _ = try await client.auth.signInWithOAuth(
            provider: .google,
            redirectTo: Self.authCallbackURL
        )
    }

    func handleAuthCallback(_ url: URL) {
        client?.auth.handle(url)
    }

    func signOut() async throws {
        guard let client else { throw BackendError.notConfigured }
        try await client.auth.signOut()
    }

    static let authCallbackURL = URL(string: "minhsegapnhau://auth-callback")!
}

enum BackendInputValidator {
    static func normalizedEmail(_ value: String) -> String? {
        let email = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)

        guard
            email.count <= 254,
            parts.count == 2,
            !parts[0].isEmpty,
            parts[1].contains("."),
            !email.contains(where: { $0.isWhitespace })
        else {
            return nil
        }

        return email
    }

    static func isValidPassword(_ value: String) -> Bool {
        value.count >= 8 && value.count <= 128
    }

    static func isValidEmailCode(_ value: String) -> Bool {
        let code = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = code.unicodeScalars
        return digits.count == 6 && digits.allSatisfy { (48...57).contains($0.value) }
    }
}

enum BackendError: LocalizedError {
    case notConfigured
    case invalidEmail
    case invalidPassword
    case invalidIdentityToken
    case invalidVerificationCode

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Supabase has not been configured for this build."
        case .invalidEmail:
            return "Vui lòng nhập địa chỉ email hợp lệ."
        case .invalidPassword:
            return "Mật khẩu cần có từ 8 đến 128 ký tự."
        case .invalidIdentityToken:
            return "Apple không trả về thông tin xác thực hợp lệ. Vui lòng thử lại."
        case .invalidVerificationCode:
            return "Please enter the verification code from your email."
        }
    }
}
