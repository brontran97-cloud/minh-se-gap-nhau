import Foundation
import Supabase
import UIKit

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

private struct ActiveCoupleRecord: Decodable {
    let coupleID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
    }
}

private struct ReunionPlanRecord: Decodable {
    let reunionAt: String

    enum CodingKeys: String, CodingKey {
        case reunionAt = "reunion_at"
    }
}

private struct RelationshipProfileRecord: Decodable {
    let relationshipStartDate: String

    enum CodingKeys: String, CodingKey {
        case relationshipStartDate = "relationship_start_date"
    }
}

private struct MomentRecord: Decodable {
    let id: UUID
    let authorUserID: UUID
    let storageKey: String
    let caption: String?
    let placeLabel: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case authorUserID = "author_user_id"
        case storageKey = "storage_key"
        case caption
        case placeLabel = "place_label"
        case createdAt = "created_at"
    }
}

private struct CoupleProfileRecord: Decodable {
    let userID: UUID
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case displayName = "display_name"
    }
}

private struct SaveReunionParameters: Encodable {
    let pReunionAt: String
    let pTimezoneID: String
    let pLocalDatetime: String
    let pOperationID: UUID

    enum CodingKeys: String, CodingKey {
        case pReunionAt = "p_reunion_at"
        case pTimezoneID = "p_timezone_id"
        case pLocalDatetime = "p_local_datetime"
        case pOperationID = "p_operation_id"
    }
}

private struct SaveRelationshipParameters: Encodable {
    let pOperationID: UUID
    let pRelationshipStartDate: String
    let pTimezoneID: String

    enum CodingKeys: String, CodingKey {
        case pOperationID = "p_operation_id"
        case pRelationshipStartDate = "p_relationship_start_date"
        case pTimezoneID = "p_timezone_id"
    }
}

private struct PublishMomentParameters: Encodable {
    let pMomentID: UUID
    let pStorageKey: String
    let pCaption: String?
    let pPlaceLabel: String?
    let pLocationShared: Bool

    enum CodingKeys: String, CodingKey {
        case pMomentID = "p_moment_id"
        case pStorageKey = "p_storage_key"
        case pCaption = "p_caption"
        case pPlaceLabel = "p_place_label"
        case pLocationShared = "p_location_shared"
    }
}

private struct ReunionHistoryRecord: Decodable {
    let id: UUID
    let createdAt: String
    let previousReunionAt: String?
    let newReunionAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case createdAt = "created_at"
        case previousReunionAt = "previous_reunion_at"
        case newReunionAt = "new_reunion_at"
    }
}

private struct RelationshipHistoryRecord: Decodable {
    let id: UUID
    let createdAt: String
    let previousStartDate: String?
    let newStartDate: String

    enum CodingKeys: String, CodingKey {
        case id
        case createdAt = "created_at"
        case previousStartDate = "previous_start_date"
        case newStartDate = "new_start_date"
    }
}

final class SupabaseSharedSpaceRepository {
    private let client: SupabaseClient
    private let momentBucket = "couple-moments"
    private let maximumMomentCount = 100
    private let maximumImageBytes = 4_800_000

    init(client: SupabaseClient) {
        self.client = client
    }

    func activeCoupleID() async throws -> UUID {
        let session = try await client.auth.session
        let memberships: [ActiveCoupleRecord] = try await client
            .from("couple_members")
            .select("couple_id")
            .eq("user_id", value: session.user.id.uuidString)
            .eq("is_active", value: true)
            .limit(1)
            .execute()
            .value

        guard let membership = memberships.first else {
            throw SharedSpaceRepositoryError.activeCoupleRequired
        }
        return membership.coupleID
    }

    func fetchReunionDate() async throws -> Date? {
        let coupleID = try await activeCoupleID()
        let plans: [ReunionPlanRecord] = try await client
            .from("reunion_plans")
            .select("reunion_at")
            .eq("couple_id", value: coupleID.uuidString)
            .limit(1)
            .execute()
            .value

        guard let value = plans.first?.reunionAt else { return nil }
        guard let date = SharedSpaceDateCodec.parseTimestamp(value) else {
            throw SharedSpaceRepositoryError.invalidServerDate
        }
        return date
    }

    func saveReunionDate(_ date: Date, operationID: UUID = UUID()) async throws {
        let timezone = TimeZone.current
        let parameters = SaveReunionParameters(
            pReunionAt: SharedSpaceDateCodec.timestampString(from: date),
            pTimezoneID: timezone.identifier,
            pLocalDatetime: SharedSpaceDateCodec.localTimestampString(from: date, timeZone: timezone),
            pOperationID: operationID
        )
        let _: UUID = try await client
            .rpc("save_reunion_plan", params: parameters)
            .execute()
            .value
    }

    func fetchRelationshipStartDate() async throws -> String? {
        let coupleID = try await activeCoupleID()
        let profiles: [RelationshipProfileRecord] = try await client
            .from("relationship_profiles")
            .select("relationship_start_date")
            .eq("couple_id", value: coupleID.uuidString)
            .limit(1)
            .execute()
            .value
        return profiles.first?.relationshipStartDate
    }

    func saveRelationshipStartDate(_ isoDate: String, operationID: UUID = UUID()) async throws {
        guard SharedSpaceDateCodec.isValidDateOnly(isoDate) else {
            throw SharedSpaceRepositoryError.invalidRelationshipDate
        }
        let parameters = SaveRelationshipParameters(
            pOperationID: operationID,
            pRelationshipStartDate: isoDate,
            pTimezoneID: TimeZone.current.identifier
        )
        let _: UUID = try await client
            .rpc("save_relationship_start_date", params: parameters)
            .execute()
            .value
    }

    func fetchMoments() async throws -> [SharedMomentItem] {
        let coupleID = try await activeCoupleID()
        let session = try await client.auth.session
        let records: [MomentRecord] = try await client
            .from("moments")
            .select("id,author_user_id,storage_key,caption,place_label,created_at")
            .eq("couple_id", value: coupleID.uuidString)
            .is("deleted_at", value: nil)
            .order("created_at", ascending: false)
            .limit(maximumMomentCount)
            .execute()
            .value

        var authorNames: [UUID: String] = [session.user.id: "Bạn"]
        let memberIDs: [ActiveCoupleRecord] = try await client
            .from("couple_members")
            .select("couple_id")
            .eq("couple_id", value: coupleID.uuidString)
            .eq("is_active", value: true)
            .execute()
            .value
        _ = memberIDs

        for record in records where authorNames[record.authorUserID] == nil {
            let profiles: [CoupleProfileRecord] = try await client
                .from("profiles")
                .select("user_id,display_name")
                .eq("user_id", value: record.authorUserID.uuidString)
                .limit(1)
                .execute()
                .value
            authorNames[record.authorUserID] = profiles.first?.displayName ?? "Người thương"
        }

        var moments: [SharedMomentItem] = []
        moments.reserveCapacity(records.count)
        for record in records {
            guard let createdAt = SharedSpaceDateCodec.parseTimestamp(record.createdAt) else {
                continue
            }
            let signedURL = try await client.storage
                .from(momentBucket)
                .createSignedURL(path: record.storageKey, expiresIn: 600)
            let (data, response) = try await URLSession.shared.data(from: signedURL)
            guard
                let httpResponse = response as? HTTPURLResponse,
                (200..<300).contains(httpResponse.statusCode),
                !data.isEmpty
            else {
                throw SharedSpaceRepositoryError.momentDownloadFailed
            }
            moments.append(
                SharedMomentItem(
                    id: record.id,
                    authorUserID: record.authorUserID,
                    authorName: authorNames[record.authorUserID] ?? "Người thương",
                    caption: record.caption ?? "",
                    placeLabel: record.placeLabel,
                    createdAt: createdAt,
                    imageData: data
                )
            )
        }
        return moments
    }

    func publishMoment(
        image: UIImage,
        caption: String,
        placeLabel: String?,
        locationShared: Bool
    ) async throws {
        let session = try await client.auth.session
        let coupleID = try await activeCoupleID()
        let momentID = UUID()
        let imageData = try Self.jpegData(from: image, maximumBytes: maximumImageBytes)
        let storageKey = "\(coupleID.uuidString.lowercased())/\(session.user.id.uuidString.lowercased())/\(momentID.uuidString.lowercased()).jpg"
        let normalizedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPlace = placeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let parameters = PublishMomentParameters(
            pMomentID: momentID,
            pStorageKey: storageKey,
            pCaption: normalizedCaption.isEmpty ? nil : String(normalizedCaption.prefix(500)),
            pPlaceLabel: locationShared ? normalizedPlace.flatMap { $0.isEmpty ? nil : String($0.prefix(180)) } : nil,
            pLocationShared: locationShared
        )

        try await client.storage
            .from(momentBucket)
            .upload(
                storageKey,
                data: imageData,
                options: FileOptions(
                    cacheControl: "3600",
                    contentType: "image/jpeg",
                    upsert: false
                )
            )

        do {
            let publishedID: UUID = try await client
                .rpc("publish_moment", params: parameters)
                .execute()
                .value
            guard publishedID == momentID else {
                throw SharedSpaceRepositoryError.momentPublishFailed
            }
        } catch {
            // A failed publication should not leave a visible local success state.
            // A failed best-effort rollback is still covered by unlink's prefix cleanup.
            _ = try? await client.storage.from(momentBucket).remove(paths: [storageKey])
            throw error
        }
    }

    func deleteMoment(_ momentID: UUID) async throws {
        let storageKey: String = try await client
            .rpc("soft_delete_moment", params: ["p_moment_id": momentID.uuidString])
            .execute()
            .value
        try await client.storage.from(momentBucket).remove(paths: [storageKey])
    }

    func fetchHistory() async throws -> [SharedHistoryItem] {
        let coupleID = try await activeCoupleID()
        let reunionRows: [ReunionHistoryRecord] = try await client
            .from("reunion_history")
            .select("id,created_at,previous_reunion_at,new_reunion_at")
            .eq("couple_id", value: coupleID.uuidString)
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
        let relationshipRows: [RelationshipHistoryRecord] = try await client
            .from("relationship_history")
            .select("id,created_at,previous_start_date,new_start_date")
            .eq("couple_id", value: coupleID.uuidString)
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value

        let reunionItems = reunionRows.compactMap { row -> SharedHistoryItem? in
            guard let createdAt = SharedSpaceDateCodec.parseTimestamp(row.createdAt) else { return nil }
            let oldValue = row.previousReunionAt.flatMap(SharedSpaceDateCodec.parseTimestamp)
            let newValue = SharedSpaceDateCodec.parseTimestamp(row.newReunionAt)
            let detail = oldValue.map { "Từ \(SharedSpaceDateCodec.displayDate($0))" } ?? "Thiết lập lần đầu"
            return SharedHistoryItem(
                id: row.id,
                createdAt: createdAt,
                title: "Thay đổi ngày gặp lại",
                detail: newValue.map { "\(detail) · đến \(SharedSpaceDateCodec.displayDate($0))" } ?? detail
            )
        }
        let relationshipItems = relationshipRows.compactMap { row -> SharedHistoryItem? in
            guard let createdAt = SharedSpaceDateCodec.parseTimestamp(row.createdAt) else { return nil }
            let detail = row.previousStartDate.map { "Từ \($0) đến \(row.newStartDate)" } ?? "Thiết lập ngày bắt đầu yêu"
            return SharedHistoryItem(
                id: row.id,
                createdAt: createdAt,
                title: "Cập nhật ngày yêu",
                detail: detail
            )
        }
        return (reunionItems + relationshipItems).sorted { $0.createdAt > $1.createdAt }
    }

    func subscribeToChanges(
        coupleID: UUID,
        onChange: @escaping @MainActor () -> Void
    ) async throws -> SharedRealtimeSubscription {
        let channel = await client.channel("shared-space-\(coupleID.uuidString.lowercased())")
        let moments = await channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "moments",
            filter: .eq("couple_id", value: coupleID.uuidString)
        )
        let reunionPlans = await channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "reunion_plans",
            filter: .eq("couple_id", value: coupleID.uuidString)
        )
        let relationshipProfiles = await channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "relationship_profiles",
            filter: .eq("couple_id", value: coupleID.uuidString)
        )
        let memberships = await channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "couple_members",
            filter: .eq("couple_id", value: coupleID.uuidString)
        )
        try await channel.subscribeWithError()

        let tasks = [
            Task { @MainActor in for await _ in moments { onChange() } },
            Task { @MainActor in for await _ in reunionPlans { onChange() } },
            Task { @MainActor in for await _ in relationshipProfiles { onChange() } },
            Task { @MainActor in for await _ in memberships { onChange() } }
        ]
        return SharedRealtimeSubscription(client: client, channel: channel, tasks: tasks)
    }

    private static func jpegData(from image: UIImage, maximumBytes: Int) throws -> Data {
        let maximumDimension: CGFloat = 2048
        let longestSide = max(image.size.width, image.size.height)
        let scale = min(1, maximumDimension / max(longestSide, 1))
        let targetSize = CGSize(
            width: max(1, image.size.width * scale),
            height: max(1, image.size.height * scale)
        )
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resizedImage = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        for quality in [0.82, 0.72, 0.62, 0.52, 0.42] {
            if let data = resizedImage.jpegData(compressionQuality: quality),
               data.count <= maximumBytes {
                return data
            }
        }
        throw SharedSpaceRepositoryError.imageTooLarge
    }
}

final class SharedRealtimeSubscription {
    private let client: SupabaseClient
    private let channel: RealtimeChannelV2
    private let tasks: [Task<Void, Never>]

    fileprivate init(
        client: SupabaseClient,
        channel: RealtimeChannelV2,
        tasks: [Task<Void, Never>]
    ) {
        self.client = client
        self.channel = channel
        self.tasks = tasks
    }

    func cancel() async {
        tasks.forEach { $0.cancel() }
        await client.removeChannel(channel)
    }
}

enum SharedSpaceDateCodec {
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
        date.formatted(
            .dateTime.locale(Locale(identifier: "vi_VN")).day().month(.twoDigits).year()
        )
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
        case .activeCoupleRequired:
            return "Bạn cần ghép đôi trước khi sử dụng không gian chung."
        case .invalidServerDate:
            return "Ngày hẹn trên máy chủ không đúng định dạng."
        case .invalidRelationshipDate:
            return "Ngày bắt đầu yêu cần đúng định dạng ngày-tháng-năm."
        case .imageTooLarge:
            return "Ảnh quá lớn. Hãy chọn ảnh khác có dung lượng thấp hơn 4,8 MB."
        case .momentDownloadFailed:
            return "Không thể tải ảnh khoảnh khắc. Vui lòng thử làm mới."
        case .momentPublishFailed:
            return "Máy chủ không xác nhận được khoảnh khắc đã gửi."
        }
    }
}
