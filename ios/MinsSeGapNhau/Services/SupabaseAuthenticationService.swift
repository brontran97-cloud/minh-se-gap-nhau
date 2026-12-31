import Combine
import Foundation
import Supabase

@MainActor
final class SupabaseAuthenticationService: ObservableObject {
    @Published private(set) var session: Session?
    @Published private(set) var isLoading = false

    private let client: SupabaseClient
    private var observationTask: Task<Void, Never>?

    init(client: SupabaseClient) {
        self.client = client
        let authChanges = client.auth.authStateChanges

        observationTask = Task { [weak self] in
            for await (_, session) in authChanges {
                guard let self else { return }
                self.session = session
            }
        }
    }

    func sendSignInCode(to email: String) async throws {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalizedEmail.contains("@"), normalizedEmail.count <= 254 else {
            throw AuthenticationError.invalidEmail
        }

        isLoading = true
        defer { isLoading = false }
        try await client.auth.signInWithOTP(
            email: normalizedEmail,
            shouldCreateUser: true
        )
    }

    func verifySignInCode(email: String, code: String) async throws {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedEmail.contains("@"), normalizedCode.count == 6,
              normalizedCode.allSatisfy(\.isNumber) else {
            throw AuthenticationError.invalidVerificationCode
        }

        isLoading = true
        defer { isLoading = false }
        _ = try await client.auth.verifyOTP(
            email: normalizedEmail,
            token: normalizedCode,
            type: .magiclink
        )
    }

    func signOut() async throws {
        isLoading = true
        defer { isLoading = false }
        try await client.auth.signOut()
    }

    func stopObserving() {
        observationTask?.cancel()
        observationTask = nil
    }
}

enum AuthenticationError: LocalizedError {
    case invalidEmail
    case invalidVerificationCode

    var errorDescription: String? {
        switch self {
        case .invalidEmail:
            return "The email address is invalid."
        case .invalidVerificationCode:
            return "The verification code must contain six digits."
        }
    }
}
