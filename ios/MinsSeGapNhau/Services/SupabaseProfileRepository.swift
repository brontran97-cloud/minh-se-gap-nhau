import Foundation
import Supabase

struct RemoteProfile: Codable, Sendable {
    let userId: UUID
    let displayName: String
    let avatarStorageKey: String?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case displayName = "display_name"
        case avatarStorageKey = "avatar_storage_key"
    }
}

final class SupabaseProfileRepository {
    private let client: SupabaseClient
    private let bucketName = "profile-avatars"

    init(client: SupabaseClient) {
        self.client = client
    }

    func fetchCurrentProfile() async throws -> RemoteProfile? {
        let session = try await client.auth.session
        let profiles: [RemoteProfile] = try await client
            .from("profiles")
            .select()
            .eq("user_id", value: session.user.id.uuidString)
            .limit(1)
            .execute()
            .value

        return profiles.first
    }

    func saveCurrentProfile(
        displayName: String,
        avatarJPEGData: Data? = nil,
        removeAvatar: Bool = false
    ) async throws -> RemoteProfile {
        let normalizedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty, normalizedName.count <= 40 else {
            throw ProfileRepositoryError.invalidDisplayName
        }
        guard !(avatarJPEGData != nil && removeAvatar) else {
            throw ProfileRepositoryError.conflictingAvatarChanges
        }

        let session = try await client.auth.session
        let userId = session.user.id
        let existingProfile = try await fetchCurrentProfile()
        let previousAvatarKey = existingProfile?.avatarStorageKey
        var nextAvatarKey = previousAvatarKey
        var uploadedAvatarKey: String?

        if let avatarJPEGData {
            let newKey = "\(userId.uuidString.lowercased())/avatar-\(UUID().uuidString.lowercased()).jpg"
            try await client.storage
                .from(bucketName)
                .upload(
                    newKey,
                    data: avatarJPEGData,
                    options: FileOptions(
                        cacheControl: "3600",
                        contentType: "image/jpeg",
                        upsert: false
                    )
                )
            nextAvatarKey = newKey
            uploadedAvatarKey = newKey
        } else if removeAvatar {
            nextAvatarKey = nil
        }

        let profile = RemoteProfile(
            userId: userId,
            displayName: normalizedName,
            avatarStorageKey: nextAvatarKey
        )

        do {
            try await client
                .from("profiles")
                .upsert(profile, onConflict: "user_id")
                .execute()
        } catch {
            if let uploadedAvatarKey {
                _ = try? await client.storage.from(bucketName).remove(paths: [uploadedAvatarKey])
            }
            throw error
        }

        if let previousAvatarKey, previousAvatarKey != nextAvatarKey {
            _ = try? await client.storage.from(bucketName).remove(paths: [previousAvatarKey])
        }

        return profile
    }

    func signedAvatarURL(for storageKey: String) async throws -> URL {
        try await client.storage
            .from(bucketName)
            .createSignedURL(path: storageKey, expiresIn: 300)
    }
}

enum ProfileRepositoryError: LocalizedError {
    case invalidDisplayName
    case conflictingAvatarChanges

    var errorDescription: String? {
        switch self {
        case .invalidDisplayName:
            return "The display name must contain between one and forty characters."
        case .conflictingAvatarChanges:
            return "An avatar cannot be uploaded and removed in the same operation."
        }
    }
}
