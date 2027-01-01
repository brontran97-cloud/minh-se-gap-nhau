import SwiftUI
import UIKit

enum LocalProfileStorage {
    static let displayNameKey = "profile.displayName"
    private static let avatarFileName = "profile-avatar.jpg"

    static func displayNameKey(for userID: UUID?) -> String {
        guard let userID else { return displayNameKey }
        return "\(displayNameKey).\(userID.uuidString.lowercased())"
    }

    private static func avatarURL(for userID: UUID?) -> URL? {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Profiles", isDirectory: true)
        let accountDirectory = userID.map { $0.uuidString.lowercased() } ?? "local"
        return base?
            .appendingPathComponent(accountDirectory, isDirectory: true)
            .appendingPathComponent(avatarFileName)
    }

    static func normalizedDisplayName(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(40))
    }

    static func loadAvatar(for userID: UUID? = nil) -> UIImage? {
        guard let url = avatarURL(for: userID),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return UIImage(data: data)
    }

    static func encodedJPEGData(for image: UIImage) throws -> Data {
        let resizedImage = image.preparingThumbnail(of: CGSize(width: 512, height: 512)) ?? image
        guard let data = resizedImage.jpegData(compressionQuality: 0.82) else {
            throw ProfileStorageError.imageEncodingFailed
        }
        return data
    }

    static func saveAvatar(_ image: UIImage, for userID: UUID? = nil) throws {
        guard let url = avatarURL(for: userID) else {
            throw ProfileStorageError.applicationSupportUnavailable
        }
        let data = try encodedJPEGData(for: image)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }

    static func removeAvatar(for userID: UUID? = nil) throws {
        guard let url = avatarURL(for: userID) else {
            throw ProfileStorageError.applicationSupportUnavailable
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}

private enum ProfileStorageError: LocalizedError {
    case applicationSupportUnavailable
    case imageEncodingFailed

    var errorDescription: String? {
        switch self {
        case .applicationSupportUnavailable:
            return "Không thể truy cập vùng lưu hồ sơ trên thiết bị."
        case .imageEncodingFailed:
            return "Không thể xử lý ảnh đại diện này."
        }
    }
}

struct ProfileAvatarView: View {
    let image: UIImage?
    let displayName: String
    var size: CGFloat = 88

    private var initial: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map { String($0).uppercased() } ?? "?"
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initial)
                    .font(.system(size: size * 0.36, weight: .medium, design: .serif))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppTheme.burgundy)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(AppTheme.paper, lineWidth: 3))
        .accessibilityLabel("Ảnh đại diện của \(displayName.isEmpty ? "bạn" : displayName)")
    }
}
