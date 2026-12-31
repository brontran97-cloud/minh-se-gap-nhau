import Combine
import Foundation
import Supabase

@MainActor
final class SupabaseBackend: ObservableObject {
    enum State: Equatable {
        case localOnly
        case loading
        case signedOut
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
                case .initialSession, .signedIn, .tokenRefreshed, .userUpdated, .passwordRecovery:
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

    func sendEmailCode(to email: String) async throws {
        guard let client else {
            throw BackendError.notConfigured
        }

        guard let normalizedEmail = BackendInputValidator.normalizedEmail(email) else {
            throw BackendError.invalidEmail
        }

        try await client.auth.signInWithOTP(
            email: normalizedEmail,
            shouldCreateUser: true
        )
    }

    func verifyEmailCode(email: String, code: String) async throws {
        guard let client else {
            throw BackendError.notConfigured
        }

        guard
            let normalizedEmail = BackendInputValidator.normalizedEmail(email),
            BackendInputValidator.isValidEmailCode(code)
        else {
            throw BackendError.invalidVerificationCode
        }

        let normalizedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)

        _ = try await client.auth.verifyOTP(
            email: normalizedEmail,
            token: normalizedCode,
            type: .email
        )
    }

    func signOut() async throws {
        guard let client else {
            throw BackendError.notConfigured
        }
        try await client.auth.signOut()
    }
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

    static func isValidEmailCode(_ value: String) -> Bool {
        let code = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = code.unicodeScalars

        return digits.count == 6 && digits.allSatisfy { (48...57).contains($0.value) }
    }
}

enum BackendError: LocalizedError {
    case notConfigured
    case invalidEmail
    case invalidVerificationCode

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Supabase has not been configured for this build."
        case .invalidEmail:
            return "Please enter a valid email address."
        case .invalidVerificationCode:
            return "Please enter the verification code from your email."
        }
    }
}
