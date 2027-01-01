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
            var queuedJobIDs = Set(
                (UserDefaults.standard.stringArray(forKey: storageKey) ?? [])
                    .compactMap(UUID.init(uuidString:))
            )

            if let jobID {
                queuedJobIDs.insert(jobID)
                persistCleanupJobIDs(queuedJobIDs, forKey: storageKey)
            }

            // Reconcile with the server so an RPC response lost after commit
            // does not lose the cleanup job ID when the app is reopened.
            let serverJobIDs: [UUID] = try await client
                .rpc("get_my_pending_couple_cleanup_jobs")
                .execute()
                .value
            queuedJobIDs.formUnion(serverJobIDs)
            persistCleanupJobIDs(queuedJobIDs, forKey: storageKey)

            for pendingJobID in queuedJobIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
                do {
                    let response: CleanupFunctionResponse = try await client.functions.invoke(
                        "process-couple-cleanup",
                        options: FunctionInvokeOptions(
                            body: ["job_id": pendingJobID.uuidString]
                        )
                    )

                    if response.completed {
                        queuedJobIDs.remove(pendingJobID)
                        persistCleanupJobIDs(queuedJobIDs, forKey: storageKey)
                    }
                } catch {
                    // Preserve the job ID for retry after the worker lease expires
                    // or when the user explicitly retries from the pairing screen.
                    continue
                }
            }

            return queuedJobIDs.isEmpty
        } catch {
            return false
        }
    }

    private func persistCleanupJobIDs(_ jobIDs: Set<UUID>, forKey key: String) {
        let values = jobIDs
            .map(\.uuidString)
            .sorted()
        if values.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(values, forKey: key)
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
