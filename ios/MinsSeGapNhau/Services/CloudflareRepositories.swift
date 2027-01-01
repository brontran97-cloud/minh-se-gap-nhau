import Foundation
import UIKit

struct CoupleMembership: Equatable, Sendable {
    let coupleID: UUID
    let memberCount: Int
    let members: [CoupleMemberProfile]

    init(coupleID: UUID, memberCount: Int, members: [CoupleMemberProfile] = []) {
        self.coupleID = coupleID
        self.memberCount = memberCount
        self.members = members
    }
}

struct CoupleMemberProfile: Codable, Equatable, Sendable, Identifiable {
    let userID: UUID
    let displayName: String
    let location: ProfileLocation?
    var id: UUID { userID }

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case displayName = "display_name"
        case location
    }
}

struct ProfileLocation: Codable, Equatable, Sendable {
    let city: String
    let region: String?
    let country: String
    let countryCode: String
    let latitude: Double
    let longitude: Double
    let timeZoneID: String
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case city, region, country, latitude, longitude
        case countryCode = "country_code"
        case timeZoneID = "time_zone_id"
        case updatedAt = "updated_at"
    }

    var displayName: String {
        [city, region, country].compactMap { value -> String? in
            guard let value else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }.joined(separator: ", ")
    }
}

struct PairingInvitation: Equatable, Sendable {
    let id: UUID
    let token: String
    let expiresAt: Date

    var shareURL: URL {
        URL(string: "minhsegapnhau://pair?token=\(token)")!
    }
}

final class CloudflarePairingRepository {
    private let client: CloudflareAPIClient

    init(client: CloudflareAPIClient) { self.client = client }

    func currentMembership() async throws -> CoupleMembership? {
        let response: MembershipResponse = try await client.get("/v1/couples/me")
        guard let membership = response.membership else { return nil }
        return CoupleMembership(coupleID: membership.coupleID, memberCount: membership.memberCount, members: membership.members ?? [])
    }

    func createCouple() async throws -> UUID {
        let response: CoupleResponse = try await client.post("/v1/couples", body: EmptyRequest())
        return response.coupleID
    }

    func createInvitation() async throws -> PairingInvitation {
        guard let membership = try await currentMembership() else { throw PairingRepositoryError.coupleRequired }
        guard membership.memberCount == 1 else { throw PairingRepositoryError.coupleAlreadyFull }
        let response: InvitationResponse = try await client.post("/v1/invitations", body: EmptyRequest())
        guard let expiresAt = SharedSpaceDateCodec.parseTimestamp(response.expiresAt) else {
            throw PairingRepositoryError.invalidInvitationExpiry
        }
        return PairingInvitation(id: response.id, token: response.token, expiresAt: expiresAt)
    }

    func redeemInvitation(_ token: String) async throws -> UUID {
        let response: CoupleResponse = try await client.post("/v1/invitations/redeem", body: RedeemInvitationRequest(token: token))
        return response.coupleID
    }

    func endCurrentCouple() async throws -> Bool {
        let response: CleanupResponse = try await client.delete("/v1/couples/me")
        return response.cleanupComplete
    }

    func processPendingCleanup() async -> Bool {
        do {
            let response: CleanupResponse = try await client.post("/v1/cleanup/retry", body: EmptyRequest())
            return response.cleanupComplete
        } catch {
            return false
        }
    }
}

struct RemoteProfile: Codable, Sendable {
    let userId: UUID
    let displayName: String
    let avatarStorageKey: String?
    let location: ProfileLocation?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case displayName = "display_name"
        case avatarStorageKey = "avatar_key"
        case location
    }
}

final class CloudflareProfileRepository {
    private let client: CloudflareAPIClient

    init(client: CloudflareAPIClient) { self.client = client }

    func fetchCurrentProfile() async throws -> RemoteProfile? {
        let response: ProfileResponse = try await client.get("/v1/me")
        return response.profile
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

        let _: ProfileResponse = try await client.patch("/v1/me", body: ProfileUpdateRequest(displayName: normalizedName))
        if let avatarJPEGData {
            let _: AvatarResponse = try await client.uploadRaw(path: "/v1/me/avatar", data: avatarJPEGData, contentType: "image/jpeg")
        } else if removeAvatar {
            let _: DeletedResponse = try await client.delete("/v1/me/avatar")
        }
        guard let profile = try await fetchCurrentProfile() else {
            throw ProfileRepositoryError.remoteProfileMissing
        }
        return profile
    }

    func saveLocation(_ location: ProfileLocation) async throws -> RemoteProfile {
        let request = ProfileLocationRequest(
            city: location.city, region: location.region, country: location.country,
            countryCode: location.countryCode, latitude: location.latitude,
            longitude: location.longitude, timeZoneID: location.timeZoneID
        )
        let _: ProfileResponse = try await client.put("/v1/me/location", body: request)
        guard let profile = try await fetchCurrentProfile() else {
            throw ProfileRepositoryError.remoteProfileMissing
        }
        return profile
    }

    func clearLocation() async throws -> RemoteProfile {
        let _: ProfileResponse = try await client.delete("/v1/me/location")
        guard let profile = try await fetchCurrentProfile() else {
            throw ProfileRepositoryError.remoteProfileMissing
        }
        return profile
    }

    func downloadAvatarData(for storageKey: String) async throws -> Data {
        let encodedKey = storageKey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? storageKey
        return try await client.download(path: "/v1/media/" + encodedKey)
    }
}

struct SharedMomentItem: Identifiable {
    let id: UUID
    let authorUserID: UUID
    let authorName: String
    let caption: String
    let placeLabel: String?
    let createdAt: Date
    let imageData: Data
}

struct SharedHistoryItem: Identifiable {
    let id: UUID
    let createdAt: Date
    let title: String
    let detail: String
}

final class CloudflareSharedSpaceRepository {
    private let client: CloudflareAPIClient
    private let maximumMomentCount = 100
    private let maximumImageBytes = 4_800_000

    init(client: CloudflareAPIClient) { self.client = client }

    func activeCoupleID() async throws -> UUID {
        guard let membership = try await currentMembership() else {
            throw SharedSpaceRepositoryError.activeCoupleRequired
        }
        return membership.coupleID
    }

    func fetchReunionDate() async throws -> Date? {
        let response: ReunionResponse = try await client.get("/v1/reunion")
        guard let value = response.reunion?.reunionAt else { return nil }
        guard let date = SharedSpaceDateCodec.parseTimestamp(value) else {
            throw SharedSpaceRepositoryError.invalidServerDate
        }
        return date
    }

    func saveReunionDate(_ date: Date, operationID: UUID = UUID()) async throws {
        let timezone = TimeZone.current
        let _: ReunionResponse = try await client.put(
            "/v1/reunion",
            body: SaveReunionRequest(
                reunionAt: SharedSpaceDateCodec.timestampString(from: date),
                timezoneID: timezone.identifier,
                localDatetime: SharedSpaceDateCodec.localTimestampString(from: date, timeZone: timezone),
                operationID: operationID
            )
        )
    }

    func fetchRelationshipStartDate() async throws -> String? {
        let response: RelationshipResponse = try await client.get("/v1/relationship")
        return response.relationship?.relationshipStartDate
    }

    func saveRelationshipStartDate(_ isoDate: String, operationID: UUID = UUID()) async throws {
        guard SharedSpaceDateCodec.isValidDateOnly(isoDate) else {
            throw SharedSpaceRepositoryError.invalidRelationshipDate
        }
        let _: RelationshipResponse = try await client.put(
            "/v1/relationship",
            body: SaveRelationshipRequest(
                relationshipStartDate: isoDate,
                timezoneID: TimeZone.current.identifier,
                operationID: operationID
            )
        )
    }

    func fetchMoments() async throws -> [SharedMomentItem] {
        let response: MomentsResponse = try await client.get("/v1/moments")
        let records = Array((response.moments ?? []).prefix(maximumMomentCount))
        var result: [SharedMomentItem] = []
        result.reserveCapacity(records.count)

        for record in records {
            guard let createdAt = SharedSpaceDateCodec.parseTimestamp(record.createdAt) else { continue }
            let imageData = try await client.download(path: record.mediaPath)
            guard !imageData.isEmpty else { throw SharedSpaceRepositoryError.momentDownloadFailed }
            result.append(
                SharedMomentItem(
                    id: record.id,
                    authorUserID: record.authorUserID,
                    authorName: record.authorName ?? "Người thương",
                    caption: record.caption ?? "",
                    placeLabel: record.placeLabel,
                    createdAt: createdAt,
                    imageData: imageData
                )
            )
        }
        return result
    }

    func publishMoment(
        image: UIImage,
        caption: String,
        placeLabel: String?,
        locationShared: Bool
    ) async throws {
        let imageData = try Self.jpegData(from: image, maximumBytes: maximumImageBytes)
        let normalizedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPlace = placeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let metadata = MomentUploadMetadata(
            caption: normalizedCaption.isEmpty ? nil : String(normalizedCaption.prefix(500)),
            placeLabel: locationShared ? normalizedPlace.flatMap { $0.isEmpty ? nil : String($0.prefix(180)) } : nil,
            locationShared: locationShared
        )
        let _: PublishedMomentResponse = try await client.upload(
            path: "/v1/moments",
            imageData: imageData,
            contentType: "image/jpeg",
            metadata: metadata
        )
    }

    func deleteMoment(_ momentID: UUID) async throws {
        let _: DeletedResponse = try await client.delete("/v1/moments/" + momentID.uuidString.lowercased())
    }

    func fetchHistory() async throws -> [SharedHistoryItem] {
        let response: HistoryResponse = try await client.get("/v1/history")
        return (response.history ?? []).compactMap { item in
            guard let createdAt = SharedSpaceDateCodec.parseTimestamp(item.createdAt) else { return nil }
            switch item.type {
            case "reunion":
                let oldValue = item.previousReunionAt.flatMap(SharedSpaceDateCodec.parseTimestamp)
                let newValue = item.newReunionAt.flatMap(SharedSpaceDateCodec.parseTimestamp)
                let prefix = oldValue.map { "Từ \(SharedSpaceDateCodec.displayDate($0))" } ?? "Thiết lập lần đầu"
                let detail = newValue.map { "\(prefix) · đến \(SharedSpaceDateCodec.displayDate($0))" } ?? prefix
                return SharedHistoryItem(id: item.id, createdAt: createdAt, title: "Thay đổi ngày gặp lại", detail: detail)
            case "relationship":
                let detail = item.previousStartDate.map { "Từ \($0) đến \(item.newStartDate ?? "")" } ?? "Thiết lập ngày bắt đầu yêu"
                return SharedHistoryItem(id: item.id, createdAt: createdAt, title: "Cập nhật ngày yêu", detail: detail)
            default:
                return nil
            }
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    func subscribeToChanges(
        coupleID: UUID,
        onChange: @escaping @MainActor () -> Void
    ) async throws -> SharedRealtimeSubscription {
        let request = try await client.webSocketRequest(path: "/v1/realtime")
        let socket = URLSession.shared.webSocketTask(with: request)
        socket.resume()
        let listener = Task { @MainActor in
            while !Task.isCancelled {
                do {
                    let message = try await socket.receive()
                    switch message {
                    case .string(let value):
                        if value.contains("\"type\":\"connected\"") { continue }
                        onChange()
                    case .data:
                        onChange()
                    @unknown default:
                        continue
                    }
                } catch {
                    return
                }
            }
        }
        return SharedRealtimeSubscription(socket: socket, listener: listener)
    }

    private func currentMembership() async throws -> CoupleMembership? {
        let response: MembershipResponse = try await client.get("/v1/couples/me")
        guard let value = response.membership else { return nil }
        return CoupleMembership(coupleID: value.coupleID, memberCount: value.memberCount)
    }

    private static func jpegData(from image: UIImage, maximumBytes: Int) throws -> Data {
        let maximumDimension: CGFloat = 2048
        let longestSide = max(image.size.width, image.size.height)
        let scale = min(1, maximumDimension / max(longestSide, 1))
        let targetSize = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resizedImage = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: targetSize)) }
        for quality in [0.82, 0.72, 0.62, 0.52, 0.42] {
            if let data = resizedImage.jpegData(compressionQuality: quality), data.count <= maximumBytes { return data }
        }
        throw SharedSpaceRepositoryError.imageTooLarge
    }
}

final class SharedRealtimeSubscription {
    private let socket: URLSessionWebSocketTask
    private let listener: Task<Void, Never>

    fileprivate init(socket: URLSessionWebSocketTask, listener: Task<Void, Never>) {
        self.socket = socket
        self.listener = listener
    }

    func cancel() async {
        listener.cancel()
        socket.cancel(with: .normalClosure, reason: nil)
    }
}

struct SharedSpaceDateCodec {
    static func timestampString(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func parseTimestamp(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    static func localTimestampString(from date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.string(from: date)
    }

    static func isValidDateOnly(_ value: String) -> Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }

    static func displayDate(_ date: Date) -> String {
        date.formatted(.dateTime.locale(Locale(identifier: "vi_VN")).day().month(.twoDigits).year())
    }
}

private struct EmptyRequest: Encodable {}
private struct MembershipResponse: Decodable { let membership: Membership? }
private struct Membership: Decodable {
    let coupleID: UUID
    let memberCount: Int
    let members: [CoupleMemberProfile]?
    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
        case memberCount = "member_count"
        case members
    }
}
private struct CoupleResponse: Decodable {
    let coupleID: UUID
    enum CodingKeys: String, CodingKey { case coupleID = "couple_id" }
}
private struct InvitationResponse: Decodable {
    let id: UUID
    let token: String
    let expiresAt: String
    enum CodingKeys: String, CodingKey { case id, token; case expiresAt = "expires_at" }
}
private struct RedeemInvitationRequest: Encodable { let token: String }
private struct CleanupResponse: Decodable {
    let cleanupComplete: Bool
    enum CodingKeys: String, CodingKey { case cleanupComplete = "cleanup_complete" }
}
private struct ProfileResponse: Decodable { let profile: RemoteProfile? }
private struct ProfileUpdateRequest: Encodable {
    let displayName: String
    enum CodingKeys: String, CodingKey { case displayName = "display_name" }
}
private struct ProfileLocationRequest: Encodable {
    let city: String
    let region: String?
    let country: String
    let countryCode: String
    let latitude: Double
    let longitude: Double
    let timeZoneID: String
    enum CodingKeys: String, CodingKey {
        case city, region, country, latitude, longitude
        case countryCode = "country_code"
        case timeZoneID = "time_zone_id"
    }
}
private struct AvatarResponse: Decodable { let avatarKey: String; enum CodingKeys: String, CodingKey { case avatarKey = "avatar_key" } }
private struct DeletedResponse: Decodable { let deleted: Bool }
private struct ReunionResponse: Decodable { let reunion: ReunionRecord? }
private struct ReunionRecord: Decodable {
    let reunionAt: String
    enum CodingKeys: String, CodingKey { case reunionAt = "reunion_at" }
}
private struct SaveReunionRequest: Encodable {
    let reunionAt: String
    let timezoneID: String
    let localDatetime: String
    let operationID: UUID
    enum CodingKeys: String, CodingKey {
        case reunionAt = "reunion_at"
        case timezoneID = "timezone_id"
        case localDatetime = "local_datetime"
        case operationID = "operation_id"
    }
}
private struct RelationshipResponse: Decodable { let relationship: RelationshipRecord? }
private struct RelationshipRecord: Decodable {
    let relationshipStartDate: String
    enum CodingKeys: String, CodingKey { case relationshipStartDate = "relationship_start_date" }
}
private struct SaveRelationshipRequest: Encodable {
    let relationshipStartDate: String
    let timezoneID: String
    let operationID: UUID
    enum CodingKeys: String, CodingKey {
        case relationshipStartDate = "relationship_start_date"
        case timezoneID = "timezone_id"
        case operationID = "operation_id"
    }
}
private struct MomentsResponse: Decodable { let moments: [MomentRecord]? }
private struct MomentRecord: Decodable {
    let id: UUID
    let authorUserID: UUID
    let authorName: String?
    let caption: String?
    let placeLabel: String?
    let createdAt: String
    let mediaPath: String
    enum CodingKeys: String, CodingKey {
        case id
        case authorUserID = "author_user_id"
        case authorName = "author_name"
        case caption
        case placeLabel = "place_label"
        case createdAt = "created_at"
        case mediaPath = "media_path"
    }
}
private struct MomentUploadMetadata: Encodable {
    let caption: String?
    let placeLabel: String?
    let locationShared: Bool
}
private struct PublishedMomentResponse: Decodable { let id: UUID }
private struct HistoryResponse: Decodable { let history: [HistoryRecord]? }
private struct HistoryRecord: Decodable {
    let id: UUID
    let type: String
    let createdAt: String
    let previousReunionAt: String?
    let newReunionAt: String?
    let previousStartDate: String?
    let newStartDate: String?
    enum CodingKeys: String, CodingKey {
        case id, type
        case createdAt = "created_at"
        case previousReunionAt = "previous_reunion_at"
        case newReunionAt = "new_reunion_at"
        case previousStartDate = "previous_start_date"
        case newStartDate = "new_start_date"
    }
}

enum PairingRepositoryError: LocalizedError {
    case coupleRequired
    case coupleAlreadyFull
    case invalidInvitationExpiry

    var errorDescription: String? {
        switch self {
        case .coupleRequired: return "Bạn cần tạo không gian riêng trước khi gửi lời mời."
        case .coupleAlreadyFull: return "Không gian này đã có đủ hai thành viên."
        case .invalidInvitationExpiry: return "Máy chủ trả về thời hạn lời mời không hợp lệ."
        }
    }
}

enum ProfileRepositoryError: LocalizedError {
    case invalidDisplayName
    case conflictingAvatarChanges
    case remoteProfileMissing

    var errorDescription: String? {
        switch self {
        case .invalidDisplayName: return "The display name must contain between one and forty characters."
        case .conflictingAvatarChanges: return "An avatar cannot be uploaded and removed in the same operation."
        case .remoteProfileMissing: return "Không thể tải hồ sơ cá nhân vừa lưu."
        }
    }
}

enum SharedSpaceRepositoryError: LocalizedError {
    case activeCoupleRequired
    case invalidServerDate
    case invalidRelationshipDate
    case imageTooLarge
    case momentDownloadFailed
    case momentPublishFailed

    var errorDescription: String? {
        switch self {
        case .activeCoupleRequired: return "Bạn cần ghép đôi trước khi sử dụng không gian chung."
        case .invalidServerDate: return "Ngày hẹn trên máy chủ không đúng định dạng."
        case .invalidRelationshipDate: return "Ngày bắt đầu yêu cần đúng định dạng ngày-tháng-năm."
        case .imageTooLarge: return "Ảnh quá lớn. Hãy chọn ảnh khác có dung lượng thấp hơn 4,8 MB."
        case .momentDownloadFailed: return "Không thể tải ảnh khoảnh khắc. Vui lòng thử làm mới."
        case .momentPublishFailed: return "Máy chủ không xác nhận được khoảnh khắc đã gửi."
        }
    }
}
