import Foundation
import Security

struct CloudflareAuthSession: Decodable, Sendable {
    struct User: Decodable, Sendable {
        let id: UUID
        let email: String
    }

    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
    let user: User

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case user
    }
}

struct CloudflareAPIError: LocalizedError {
    let statusCode: Int
    let code: String

    var errorDescription: String? {
        switch code {
        case "authentication_required", "invalid_refresh_token":
            return "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại."
        case "email_not_verified":
            return "Vui lòng xác minh email trước khi đăng nhập."
        case "email_delivery_not_configured":
            return "Máy chủ chưa cấu hình dịch vụ gửi email xác minh."
        case "email_delivery_failed":
            return "Không thể gửi email. Vui lòng thử lại sau."
        case "rate_limit_exceeded":
            return "Bạn thao tác quá nhanh. Vui lòng đợi một chút rồi thử lại."
        case "auth_protection_unavailable":
            return "Hệ thống xác thực đang tạm thời không khả dụng. Vui lòng thử lại sau."
        case "identity_provider_unavailable":
            return "Không thể xác minh tài khoản với nhà cung cấp. Vui lòng thử lại sau."
        case "user_already_paired":
            return "Tài khoản này đã được ghép đôi."
        case "user_already_paired_or_couple_full":
            return "Tài khoản đã ghép đôi hoặc không gian đã đủ hai thành viên."
        case "invitation_invalid_expired_or_used":
            return "Link mời không hợp lệ, đã hết hạn hoặc đã được sử dụng."
        case "couple_required":
            return "Bạn cần ghép đôi trước khi sử dụng không gian chung."
        case "couple_already_full":
            return "Không gian này đã có đủ hai thành viên."
        default:
            return "Yêu cầu không thành công (\(statusCode)). Vui lòng thử lại."
        }
    }
}

actor CloudflareAPIClient {
    private let baseURL: URL
    private let session: URLSession
    private var accessToken: String?
    private var accessTokenExpiresAt: Date?
    private var refreshToken: String?
    private var currentUser: CloudflareAuthSession.User?

    init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
        self.refreshToken = CloudflareTokenStore.load()
    }

    func setSession(_ value: CloudflareAuthSession) {
        accessToken = value.accessToken
        accessTokenExpiresAt = Date().addingTimeInterval(TimeInterval(max(value.expiresIn - 60, 60)))
        refreshToken = value.refreshToken
        currentUser = value.user
        CloudflareTokenStore.save(value.refreshToken)
    }

    func clearSession() {
        accessToken = nil
        accessTokenExpiresAt = nil
        refreshToken = nil
        currentUser = nil
        CloudflareTokenStore.clear()
    }

    func userID() -> UUID? { currentUser?.id }

    func restoreSession() async throws -> CloudflareAuthSession.User? {
        guard let refreshToken else { return nil }
        let body = try JSONEncoder().encode(RefreshRequest(refreshToken: refreshToken))
        let request = try makeRequest(path: "/v1/auth/refresh", method: "POST", body: body, authenticated: false)
        let (data, response) = try await session.data(for: request)
        do {
            try validate(response: response, data: data)
        } catch let error as CloudflareAPIError where error.statusCode == 401 {
            clearSession()
            throw error
        }
        let value = try JSONDecoder().decode(CloudflareAuthSession.self, from: data)
        setSession(value)
        return value.user
    }

    func get<Value: Decodable>(_ path: String, as type: Value.Type = Value.self) async throws -> Value {
        try await send(path: path, method: "GET", body: nil, contentType: nil, as: type)
    }

    func post<Body: Encodable, Value: Decodable>(_ path: String, body: Body, as type: Value.Type = Value.self) async throws -> Value {
        let data = try JSONEncoder().encode(body)
        return try await send(path: path, method: "POST", body: data, contentType: "application/json", as: type)
    }

    func put<Body: Encodable, Value: Decodable>(_ path: String, body: Body, as type: Value.Type = Value.self) async throws -> Value {
        let data = try JSONEncoder().encode(body)
        return try await send(path: path, method: "PUT", body: data, contentType: "application/json", as: type)
    }

    func patch<Body: Encodable, Value: Decodable>(_ path: String, body: Body, as type: Value.Type = Value.self) async throws -> Value {
        let data = try JSONEncoder().encode(body)
        return try await send(path: path, method: "PATCH", body: data, contentType: "application/json", as: type)
    }

    func delete<Value: Decodable>(_ path: String, as type: Value.Type = Value.self) async throws -> Value {
        try await send(path: path, method: "DELETE", body: nil, contentType: nil, as: type)
    }

    func upload<Metadata: Encodable, Value: Decodable>(
        path: String,
        imageData: Data,
        contentType: String,
        metadata: Metadata,
        as type: Value.Type = Value.self
    ) async throws -> Value {
        let encoded = try JSONEncoder().encode(metadata)
        let fields = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] ?? [:]
        var request = try makeRequest(path: path, method: "POST", body: imageData, authenticated: true)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        for (key, value) in fields {
            let header = key == "caption" ? "X-Moment-Caption" : key == "placeLabel" ? "X-Moment-Place" : key == "locationShared" ? "X-Location-Shared" : nil
            if let header, !(value is NSNull) {
                if let boolean = value as? Bool {
                    request.setValue(boolean ? "true" : "false", forHTTPHeaderField: header)
                } else {
                    request.setValue(String(describing: value), forHTTPHeaderField: header)
                }
            }
        }
        return try await execute(request, as: type)
    }

    func uploadRaw<Value: Decodable>(path: String, data: Data, contentType: String, as type: Value.Type = Value.self) async throws -> Value {
        var request = try makeRequest(path: path, method: "POST", body: data, authenticated: true)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        return try await execute(request, as: type)
    }

    func download(path: String) async throws -> Data {
        let request = try makeRequest(path: path, method: "GET", body: nil, authenticated: true)
        var (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 401, refreshToken != nil {
            _ = try await restoreSession()
            var retry = request
            retry.setValue(accessToken.map { "Bearer \($0)" }, forHTTPHeaderField: "Authorization")
            (data, response) = try await session.data(for: retry)
        }
        try validate(response: response, data: data)
        return data
    }

    func absoluteURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        components?.path = path
        components?.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components?.url else { throw URLError(.badURL) }
        return url
    }

    func webSocketRequest(path: String) async throws -> URLRequest {
        if refreshToken != nil, accessTokenExpiresAt.map({ $0 <= Date().addingTimeInterval(30) }) ?? true {
            _ = try await restoreSession()
        }
        guard let accessToken else { throw CloudflareAPIError(statusCode: 401, code: "authentication_required") }
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        components?.scheme = baseURL.scheme == "https" ? "wss" : "ws"
        components?.path = path
        guard let url = components?.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func send<Value: Decodable>(
        path: String,
        method: String,
        body: Data?,
        contentType: String?,
        as type: Value.Type
    ) async throws -> Value {
        var request = try makeRequest(path: path, method: method, body: body, authenticated: true)
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        return try await execute(request, as: type)
    }

    private func execute<Value: Decodable>(_ request: URLRequest, as type: Value.Type) async throws -> Value {
        var (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 401, refreshToken != nil {
            _ = try await restoreSession()
            var retry = request
            retry.setValue(accessToken.map { "Bearer \($0)" }, forHTTPHeaderField: "Authorization")
            (data, response) = try await session.data(for: retry)
        }
        try validate(response: response, data: data)
        return try JSONDecoder().decode(type, from: data)
    }

    private func makeRequest(path: String, method: String, body: Data?, authenticated: Bool) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 30
        if authenticated, let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            let error = (try? JSONDecoder().decode(ErrorResponse.self, from: data))?.error ?? "request_failed"
            throw CloudflareAPIError(statusCode: http.statusCode, code: error)
        }
    }
}

private struct RefreshRequest: Encodable {
    let refreshToken: String
    enum CodingKeys: String, CodingKey { case refreshToken = "refresh_token" }
}

private struct ErrorResponse: Decodable { let error: String }

enum CloudflareTokenStore {
    private static let service = "vn.minhsegapnhau.session"
    private static let account = "refresh-token"

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            var insert = query
            attributes.forEach { insert[$0.key] = $0.value }
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
