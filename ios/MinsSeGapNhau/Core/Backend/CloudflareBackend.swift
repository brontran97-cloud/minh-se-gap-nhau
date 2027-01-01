import AuthenticationServices
import Combine
import Foundation
import UIKit

@MainActor
final class CloudflareBackend: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    enum State: Equatable {
        case localOnly
        case loading
        case signedOut
        case passwordRecovery(UUID)
        case signedIn(UUID)
    }

    let client: CloudflareAPIClient?
    @Published private(set) var state: State
    @Published private(set) var isConfigured: Bool
    private var restoreTask: Task<Void, Never>?
    private var pendingPasswordResetToken: String?
    private var webAuthenticationSession: ASWebAuthenticationSession?

    init(bundle: Bundle = .main) {
        guard let configuration = CloudflareConfiguration.load(from: bundle) else {
            client = nil
            isConfigured = false
            state = .localOnly
            super.init()
            return
        }

        let apiClient = CloudflareAPIClient(baseURL: configuration.apiURL)
        client = apiClient
        isConfigured = true
        state = .loading
        super.init()
        restoreTask = Task { [weak self, apiClient] in
            do {
                if let user = try await apiClient.restoreSession() {
                    self?.state = .signedIn(user.id)
                } else {
                    self?.state = .signedOut
                }
            } catch {
                self?.state = .signedOut
            }
        }
    }

    var currentUserID: UUID? {
        guard case let .signedIn(userID) = state else { return nil }
        return userID
    }

    func signInWithPassword(email: String, password: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard let normalizedEmail = BackendInputValidator.normalizedEmail(email) else { throw BackendError.invalidEmail }
        guard BackendInputValidator.isValidPassword(password) else { throw BackendError.invalidPassword }
        let session: CloudflareAuthSession = try await client.post(
            "/v1/auth/login",
            body: EmailPasswordRequest(email: normalizedEmail, password: password)
        )
        await client.setSession(session)
        state = .signedIn(session.user.id)
    }

    func createAccount(email: String, password: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard let normalizedEmail = BackendInputValidator.normalizedEmail(email) else { throw BackendError.invalidEmail }
        guard BackendInputValidator.isValidPassword(password) else { throw BackendError.invalidPassword }
        let _: VerificationResponse = try await client.post(
            "/v1/auth/register",
            body: EmailPasswordRequest(email: normalizedEmail, password: password)
        )
    }

    func sendPasswordReset(to email: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard let normalizedEmail = BackendInputValidator.normalizedEmail(email) else { throw BackendError.invalidEmail }
        let _: AcceptedResponse = try await client.post(
            "/v1/auth/password-reset/request",
            body: PasswordResetRequest(email: normalizedEmail)
        )
    }

    func updatePassword(_ password: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard BackendInputValidator.isValidPassword(password) else { throw BackendError.invalidPassword }
        if let token = pendingPasswordResetToken {
            let _: UpdatedResponse = try await client.post(
                "/v1/auth/password-reset/complete",
                body: CompletePasswordResetRequest(token: token, password: password)
            )
            pendingPasswordResetToken = nil
            await client.clearSession()
            state = .signedOut
        } else {
            let _: UpdatedResponse = try await client.post(
                "/v1/auth/password/update",
                body: PasswordUpdateRequest(password: password)
            )
            await client.clearSession()
            state = .signedOut
        }
    }

    func signInWithApple(idToken: String, nonce: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        guard !idToken.isEmpty, !nonce.isEmpty else { throw BackendError.invalidIdentityToken }
        let session: CloudflareAuthSession = try await client.post(
            "/v1/auth/apple",
            body: AppleIdentityRequest(identityToken: idToken, nonce: nonce)
        )
        await client.setSession(session)
        state = .signedIn(session.user.id)
    }

    func signInWithGoogle() async throws {
        guard let client else { throw BackendError.notConfigured }
        let expectedState = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let authorizationURL = try await client.absoluteURL(
            path: "/v1/auth/google/start",
            queryItems: [URLQueryItem(name: "state", value: expectedState)]
        )
        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authorizationURL,
                callbackURLScheme: "minhsegapnhau"
            ) { url, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: BackendError.invalidIdentityToken)
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            webAuthenticationSession = session
            if !session.start() {
                webAuthenticationSession = nil
                continuation.resume(throwing: BackendError.googleSignInNotConfigured)
            }
        }
        webAuthenticationSession = nil

        let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)
        let values = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })
        guard values["state"] == expectedState else { throw BackendError.invalidIdentityToken }
        if let error = values["error"] { throw CloudflareAPIError(statusCode: 401, code: error) }
        guard let code = values["code"] else { throw BackendError.invalidIdentityToken }

        let session: CloudflareAuthSession = try await client.post(
            "/v1/auth/google/exchange",
            body: GoogleCodeExchangeRequest(code: code, state: expectedState)
        )
        await client.setSession(session)
        state = .signedIn(session.user.id)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    func handleAuthCallback(_ url: URL) {
        guard let client else { return }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let values = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })
        if let token = values["token"], url.path.contains("verify-email") {
            Task {
                do {
                    let _: VerifiedResponse = try await client.post("/v1/auth/verify-email", body: TokenRequest(token: token))
                    state = .signedOut
                } catch { state = .signedOut }
            }
        } else if values["mode"] == "recovery" || url.path.contains("password-reset") {
            pendingPasswordResetToken = values["token"]
            state = .passwordRecovery(currentUserID ?? UUID())
        } else if let refreshToken = values["refresh_token"], let accessToken = values["access_token"] {
            Task {
                let user = AuthSessionDecoder.user(from: accessToken)
                guard let user else { return }
                let session = CloudflareAuthSession(
                    accessToken: accessToken,
                    refreshToken: refreshToken,
                    expiresIn: 900,
                    user: user
                )
                await client.setSession(session)
                state = .signedIn(user.id)
            }
        }
    }

    func signOut() async throws {
        guard let client else { throw BackendError.notConfigured }
        do {
            let refresh = CloudflareTokenStore.load() ?? ""
            let _: SignedOutResponse = try await client.post("/v1/auth/logout", body: LogoutRequest(refreshToken: refresh))
        } catch {
            await client.clearSession()
            state = .signedOut
            throw error
        }
        await client.clearSession()
        state = .signedOut
    }
}

private struct EmailPasswordRequest: Encodable {
    let email: String
    let password: String
}
private struct PasswordResetRequest: Encodable { let email: String }
private struct PasswordUpdateRequest: Encodable { let password: String }
private struct CompletePasswordResetRequest: Encodable { let token: String; let password: String }
private struct GoogleCodeExchangeRequest: Encodable { let code: String; let state: String }
private struct AppleIdentityRequest: Encodable {
    let identityToken: String
    let nonce: String
    enum CodingKeys: String, CodingKey {
        case identityToken = "identity_token"
        case nonce
    }
}
private struct TokenRequest: Encodable { let token: String }
private struct LogoutRequest: Encodable {
    let refreshToken: String
    enum CodingKeys: String, CodingKey { case refreshToken = "refresh_token" }
}
private struct VerificationResponse: Decodable { let verificationRequired: Bool }
private struct AcceptedResponse: Decodable { let accepted: Bool }
private struct UpdatedResponse: Decodable { let passwordUpdated: Bool }
private struct VerifiedResponse: Decodable { let verified: Bool }
private struct SignedOutResponse: Decodable { let signedOut: Bool }

private enum AuthSessionDecoder {
    static func user(from token: String) -> CloudflareAuthSession.User? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subject = claims["sub"] as? String,
              let id = UUID(uuidString: subject),
              let email = claims["email"] as? String else { return nil }
        return CloudflareAuthSession.User(id: id, email: email)
    }
}

enum BackendInputValidator {
    static func normalizedEmail(_ value: String) -> String? {
        let email = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard email.count <= 254, parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !email.contains(where: { $0.isWhitespace }) else { return nil }
        return email
    }

    static func isValidPassword(_ value: String) -> Bool { value.count >= 8 && value.count <= 128 }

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
    case googleSignInNotConfigured

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Cloudflare API chưa được cấu hình cho bản dựng này."
        case .invalidEmail: return "Vui lòng nhập địa chỉ email hợp lệ."
        case .invalidPassword: return "Mật khẩu cần có từ 8 đến 128 ký tự."
        case .invalidIdentityToken: return "Apple không trả về thông tin xác thực hợp lệ. Vui lòng thử lại."
        case .invalidVerificationCode: return "Mã xác minh không hợp lệ."
        case .googleSignInNotConfigured: return "Đăng nhập Google chưa được cấu hình. Cần hoàn tất OAuth Client ID và callback."
        }
    }
}
