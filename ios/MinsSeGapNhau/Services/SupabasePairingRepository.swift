import Foundation
import Supabase

struct CoupleMembership: Equatable, Sendable {
    let coupleID: UUID
    let memberCount: Int
}

struct PairingInvitation: Equatable, Sendable {
    let id: UUID
    let token: String
    let expiresAt: Date

    var shareURL: URL {
        URL(string: "minhsegapnhau://pair?token=\(token)")!
    }
}

private struct CoupleMembershipRecord: Decodable {
    let coupleID: UUID
    let userID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
        case userID = "user_id"
    }
}

private struct CreateInvitationParameters: Encodable {
    let pTokenHash: String
    let pExpiresAt: String

    enum CodingKeys: String, CodingKey {
        case pTokenHash = "p_token_hash"
        case pExpiresAt = "p_expires_at"
    }
}

private struct RedeemInvitationParameters: Encodable {
    let pTokenHash: String

    enum CodingKeys: String, CodingKey {
        case pTokenHash = "p_token_hash"
    }
}

private struct CleanupFunctionResponse: Decodable {
    let completed: Bool
}

final class SupabasePairingRepository {
    private let client: SupabaseClient
    private let invitationLifetime: TimeInterval = 24 * 60 * 60
    private let cleanupJobKeyPrefix = "couple.cleanup.pending-job."

    init(client: SupabaseClient) {
        self.client = client
    }

    func currentMembership() async throws -> CoupleMembership? {
        let session = try await client.auth.session
        let ownMemberships: [CoupleMembershipRecord] = try await client
            .from("couple_members")
            .select("couple_id,user_id")
            .eq("user_id", value: session.user.id.uuidString)
            .eq("is_active", value: true)
            .limit(1)
            .execute()
            .value

        guard let ownMembership = ownMemberships.first else {
            return nil
        }

        let members: [CoupleMembershipRecord] = try await client
            .from("couple_members")
            .select("couple_id,user_id")
            .eq("couple_id", value: ownMembership.coupleID.uuidString)
            .eq("is_active", value: true)
            .execute()
            .value

        return CoupleMembership(
            coupleID: ownMembership.coupleID,
            memberCount: members.count
        )
    }

    func createCouple() async throws -> UUID {
        let coupleID: UUID = try await client
            .rpc("create_couple")
            .execute()
            .value
        return coupleID
    }

    func createInvitation() async throws -> PairingInvitation {
        guard let membership = try await currentMembership() else {
            throw PairingRepositoryError.coupleRequired
        }
        guard membership.memberCount == 1 else {
            throw PairingRepositoryError.coupleAlreadyFull
        }

        let token = try PairingTokenCodec.generate()
        let tokenHash = try PairingTokenCodec.sha256Hash(for: token)
        let expiresAt = Date().addingTimeInterval(invitationLifetime)
        let parameters = CreateInvitationParameters(
            pTokenHash: tokenHash,
            pExpiresAt: Self.iso8601String(from: expiresAt)
        )

        let invitationID: UUID = try await client
            .rpc("create_invitation", params: parameters)
            .execute()
            .value

        return PairingInvitation(id: invitationID, token: token, expiresAt: expiresAt)
    }

    func redeemInvitation(_ token: String) async throws -> UUID {
        let tokenHash = try PairingTokenCodec.sha256Hash(for: token)
        let parameters = RedeemInvitationParameters(pTokenHash: tokenHash)
        let coupleID: UUID = try await client
            .rpc("redeem_invitation", params: parameters)
            .execute()
            .value
        return coupleID
    }

    func endCurrentCouple() async throws -> Bool {
        let cleanupJobID: UUID = try await client
            .rpc("end_couple")
            .execute()
            .value

        return await processPendingCleanup(jobID: cleanupJobID)
    }

    func processPendingCleanup() async -> Bool {
        await processPendingCleanup(jobID: nil)
    }

    private func processPendingCleanup(jobID: UUID?) async -> Bool {
        do {
            let session = try await client.auth.session
            let storageKey = cleanupJobKeyPrefix + session.user.id.uuidString.lowercased()
            let storedJobID = UserDefaults.standard.string(forKey: storageKey)
                .flatMap(UUID.init(uuidString:))
            let requestedJobID = jobID ?? storedJobID

            guard let requestedJobID else {
                return true
            }

            // Persist before the network request. If the app closes or the
            // response is lost, the same job can be retried after sign-in.
            UserDefaults.standard.set(requestedJobID.uuidString, forKey: storageKey)

            let response: CleanupFunctionResponse = try await client.functions.invoke(
                "process-couple-cleanup",
                options: FunctionInvokeOptions(
                    body: ["job_id": requestedJobID.uuidString]
                )
            )

            guard response.completed else {
                return false
            }

            UserDefaults.standard.removeObject(forKey: storageKey)
            return true
        } catch {
            return false
        }
    }

    private static func iso8601String(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

enum PairingRepositoryError: LocalizedError {
    case coupleRequired
    case coupleAlreadyFull

    var errorDescription: String? {
        switch self {
        case .coupleRequired:
            return "Bạn cần tạo không gian riêng trước khi gửi lời mời."
        case .coupleAlreadyFull:
            return "Không gian này đã có đủ hai thành viên."
        }
    }
}
