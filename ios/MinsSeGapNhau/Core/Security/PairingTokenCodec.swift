import CryptoKit
import Foundation
import Security

enum PairingTokenCodec {
    private static let tokenByteCount = 32
    private static let encodedTokenLength = 43

    static func generate() throws -> String {
        var randomBytes = Data(count: tokenByteCount)
        let status = randomBytes.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let baseAddress = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, baseAddress)
        }
        guard status == errSecSuccess else {
            throw PairingTokenError.secureRandomGenerationFailed
        }
        return encode(randomBytes)
    }

    static func isValid(_ token: String) -> Bool {
        decode(token) != nil
    }

    static func sha256Hash(for token: String) throws -> String {
        guard let tokenData = decode(token) else {
            throw PairingTokenError.invalidFormat
        }
        return SHA256.hash(data: tokenData)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func decode(_ token: String) -> Data? {
        let normalized = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.unicodeScalars.count == encodedTokenLength else { return nil }

        let isURLSafe = normalized.unicodeScalars.allSatisfy { scalar in
            (48...57).contains(scalar.value)
                || (65...90).contains(scalar.value)
                || (97...122).contains(scalar.value)
                || scalar.value == 45
                || scalar.value == 95
        }
        guard isURLSafe else { return nil }

        let base64 = normalized
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let paddingCount = (4 - base64.count % 4) % 4
        let paddedBase64 = base64 + String(repeating: "=", count: paddingCount)

        guard let data = Data(base64Encoded: paddedBase64),
              data.count == tokenByteCount,
              encode(data) == normalized else {
            return nil
        }
        return data
    }
}

enum PairingTokenError: LocalizedError {
    case secureRandomGenerationFailed
    case invalidFormat

    var errorDescription: String? {
        switch self {
        case .secureRandomGenerationFailed:
            return "Không thể tạo mã mời an toàn. Vui lòng thử lại."
        case .invalidFormat:
            return "Đường dẫn ghép đôi không hợp lệ."
        }
    }
}
