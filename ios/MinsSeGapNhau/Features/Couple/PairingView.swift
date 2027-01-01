import SwiftUI
import UIKit

struct PairingView: View {
    @EnvironmentObject private var backend: CloudflareBackend
    @EnvironmentObject private var linkRouter: AppLinkRouter

    @State private var membership: CoupleMembership?
    @State private var invitation: PairingInvitation?
    @State private var inviteToken = ""
    @State private var isLoading = false
    @State private var isUnlinkConfirmationPresented = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var cleanupNeedsRetry = false
    @State private var realtimeSubscription: SharedRealtimeSubscription?

    private var repository: CloudflarePairingRepository? {
        backend.client.map { CloudflarePairingRepository(client: $0) }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                intro

                if backend.client == nil {
                    localOnlyNotice
                } else if isLoading && membership == nil {
                    ProgressView().tint(AppTheme.burgundy).padding(.vertical, 24)
                } else if let membership {
                    membershipContent(membership)
                } else {
                    invitationEntry
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.burgundy)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(AppTypography.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if cleanupNeedsRetry {
                    Button {
                        Task { await retrySharedDataCleanup() }
                    } label: {
                        Label("Thử xóa dữ liệu còn lại", systemImage: "arrow.clockwise")
                            .font(AppTypography.secondary.weight(.semibold))
                            .foregroundStyle(AppTheme.burgundy)
                    }
                    .disabled(isLoading)
                }
            }
            .padding(22)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.ivory.ignoresSafeArea())
        .navigationTitle("Kết nối hai người")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refreshMembership() }
                } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(AppTheme.burgundy)
                }
                .disabled(isLoading || backend.client == nil)
                .accessibilityLabel("Làm mới trạng thái ghép đôi")
            }
        }
        .task {
            inviteToken = linkRouter.pendingInvitationToken ?? inviteToken
            await refreshMembership()
        }
        .onDisappear {
            Task {
                await realtimeSubscription?.cancel()
                realtimeSubscription = nil
            }
        }
        .confirmationDialog(
            "Huỷ liên kết với người thương?",
            isPresented: $isUnlinkConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Xác nhận hủy và xóa dữ liệu chung", role: .destructive) {
                Task { await endRelationship() }
            }
            Button("Giữ nguyên", role: .cancel) {}
        } message: {
            Text("Thao tác này sẽ xóa vĩnh viễn toàn bộ Moments và ảnh chung, ngày gặp lại cùng lịch sử, ngày bắt đầu yêu và lịch sử quan hệ, cũng như lời mời đang chờ. Cả hai tài khoản và hồ sơ cá nhân vẫn được giữ lại. Sau khi hủy, hai bạn có thể ghép đôi với người khác. Không thể hoàn tác.")
        }
    }

    private var intro: some View {
        VStack(spacing: 9) {
            Image(systemName: "person.2.circle")
                .font(.system(size: 42, weight: .ultraLight))
                .foregroundStyle(AppTheme.dustyRose)
            Text("Không gian riêng của chúng mình")
                .font(AppTypography.sectionTitle)
                .foregroundStyle(AppTheme.charcoal)
            Text("Một không gian chỉ có hai tài khoản. Không ai khác có thể tham gia khi hai bạn đang kết nối.")
                .font(AppTypography.secondary)
                .foregroundStyle(AppTheme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 14)
    }

    private var localOnlyNotice: some View {
        VStack(spacing: 12) {
            Image(systemName: "icloud.slash")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(AppTheme.muted)
            Text("Chưa kết nối máy chủ")
                .font(AppTypography.cardTitle)
                .foregroundStyle(AppTheme.charcoal)
            Text("Ghép đôi bằng link và đồng bộ giữa hai tài khoản sẽ khả dụng sau khi cấu hình Cloudflare.")
                .font(AppTypography.secondary)
                .foregroundStyle(AppTheme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var invitationEntry: some View {
        VStack(spacing: 16) {
            Button {
                Task { await createPrivateSpace() }
            } label: {
                Label("Tạo không gian riêng", systemImage: "heart.fill")
                    .font(AppTypography.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(AppTheme.burgundy, in: Capsule())
            }
            .disabled(isLoading || !inviteToken.isEmpty)

            HStack(spacing: 12) {
                Rectangle().fill(AppTheme.border).frame(height: 1)
                Text("HOẶC").font(AppTypography.caption.weight(.semibold)).foregroundStyle(AppTheme.muted)
                Rectangle().fill(AppTheme.border).frame(height: 1)
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 9) {
                Text("Link mời từ người ấy")
                    .font(AppTypography.label)
                    .foregroundStyle(AppTheme.muted)
                TextField("Mã mời sẽ tự điền khi bạn mở link", text: $inviteToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
                    .padding(15)
                    .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.border, lineWidth: 1))
                Button {
                    Task { await joinPrivateSpace() }
                } label: {
                    Label("Xác nhận ghép đôi", systemImage: "person.2")
                        .font(AppTypography.body.weight(.semibold))
                        .foregroundStyle(AppTheme.burgundy)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AppTheme.paper, in: Capsule())
                        .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
                }
                .disabled(isLoading || !PairingTokenCodec.isValid(inviteToken))
            }
        }
        .padding(18)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func membershipContent(_ membership: CoupleMembership) -> some View {
        if membership.memberCount >= 2 {
            VStack(spacing: 12) {
                Image(systemName: "heart.circle.fill")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(AppTheme.burgundy)
                Text("Hai bạn đã ghép đôi")
                    .font(AppTypography.sectionTitle)
                    .foregroundStyle(AppTheme.charcoal)
                Text("Không gian riêng đã có đủ hai thành viên. Tài khoản thứ ba không thể tham gia.")
                    .font(AppTypography.secondary)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)
                if membership.members.count == 2 {
                    CoupleLocationCard(members: membership.members, currentUserID: backend.currentUserID)
                }

                Button(role: .destructive) {
                    isUnlinkConfirmationPresented = true
                } label: {
                    Label("Huỷ liên kết", systemImage: "heart.slash")
                        .font(AppTypography.secondary.weight(.semibold))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .disabled(isLoading)
            }
            .padding(22)
            .frame(maxWidth: .infinity)
            .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            VStack(spacing: 14) {
                Image(systemName: "envelope.badge.heart")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(AppTheme.dustyRose)
                Text("Đang chờ người thương tham gia")
                    .font(AppTypography.cardTitle)
                    .foregroundStyle(AppTheme.charcoal)
                Text("Gửi đường link này cho đúng một người. Link chỉ sử dụng được một lần và hết hạn sau 24 giờ.")
                    .font(AppTypography.secondary)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)

                if let invitation {
                    Text(invitation.shareURL.absoluteString)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(AppTheme.burgundy)
                        .textSelection(.enabled)
                        .padding(15)
                        .frame(maxWidth: .infinity)
                        .background(AppTheme.ivory, in: RoundedRectangle(cornerRadius: 14))
                    Text("Hết hạn: \(invitation.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)
                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = invitation.shareURL.absoluteString
                            statusMessage = "Đã sao chép link mời."
                        } label: {
                            Label("Sao chép link", systemImage: "doc.on.doc")
                                .font(AppTypography.secondary.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(AppTheme.burgundy, in: Capsule())
                        }
                        ShareLink(item: invitation.shareURL.absoluteString) {
                            Label("Gửi link", systemImage: "square.and.arrow.up")
                                .font(AppTypography.secondary.weight(.semibold))
                                .foregroundStyle(AppTheme.burgundy)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(AppTheme.ivory, in: Capsule())
                        }
                    }
                }

                Button {
                    Task { await createInvitation() }
                } label: {
                    Text(invitation == nil ? "Tạo link mời" : "Tạo link mời mới")
                        .font(AppTypography.secondary.weight(.semibold))
                        .foregroundStyle(AppTheme.burgundy)
                }
                .disabled(isLoading)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    @MainActor
    private func refreshMembership() async {
        guard let repository else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            membership = try await repository.currentMembership()
            if membership?.memberCount != 1 { invitation = nil }
            if membership == nil {
                cleanupNeedsRetry = !(await repository.processPendingCleanup())
                await realtimeSubscription?.cancel()
                realtimeSubscription = nil
            } else {
                // Subscribe while awaiting the invitee as well, so the creator
                // receives the membership_changed event when the second partner joins.
                await startLocationRealtimeUpdates()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func startLocationRealtimeUpdates() async {
        guard realtimeSubscription == nil, let membership, let client = backend.client else { return }
        let sharedRepository = CloudflareSharedSpaceRepository(client: client)
        do {
            realtimeSubscription = try await sharedRepository.subscribeToChanges(coupleID: membership.coupleID) {
                Task { await refreshMembership() }
            }
        } catch {
            // Manual refresh remains available if realtime is unavailable.
        }
    }

    @MainActor
    private func createPrivateSpace() async {
        guard let repository else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }
        do {
            let coupleID = try await repository.createCouple()

            // Keep the newly created membership visible even if invitation creation
            // fails, so the user can retry the invitation instead of creating a
            // second couple and receiving a misleading "already paired" error.
            membership = CoupleMembership(coupleID: coupleID, memberCount: 1)
            invitation = try await repository.createInvitation()
            await startLocationRealtimeUpdates()
            statusMessage = "Không gian riêng đã được tạo. Hãy gửi link cho người thương."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func createInvitation() async {
        guard let repository else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }
        do {
            invitation = try await repository.createInvitation()
            statusMessage = "Link mời đã sẵn sàng để chia sẻ."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func joinPrivateSpace() async {
        guard let repository else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }
        do {
            _ = try await repository.redeemInvitation(inviteToken)
            membership = try await repository.currentMembership()
            await startLocationRealtimeUpdates()
            invitation = nil
            inviteToken = ""
            linkRouter.clearPendingInvitation()
            statusMessage = "Hai bạn đã kết nối thành công."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func endRelationship() async {
        guard let repository else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }
        do {
            let cleanupCompleted = try await repository.endCurrentCouple()
            membership = nil
            await realtimeSubscription?.cancel()
            realtimeSubscription = nil
            invitation = nil
            WidgetSnapshotStore.clearReunionDate()
            UserDefaults.standard.removeObject(forKey: "relationshipStartDateISO")
            cleanupNeedsRetry = !cleanupCompleted
            statusMessage = cleanupCompleted
                ? "Liên kết đã được huỷ và dữ liệu chung đã được xóa."
                : "Liên kết đã bị vô hiệu hóa. Một số ảnh chưa xóa được; hệ thống sẽ thử lại. Bạn có thể yêu cầu thử lại bên dưới."
        } catch {
            // The database transaction may have committed even if the client
            // lost the RPC response. Reconcile with canonical membership state
            // and discover queued cleanup jobs before showing an error.
            do {
                membership = try await repository.currentMembership()
                if membership == nil {
                    invitation = nil
                    WidgetSnapshotStore.clearReunionDate()
                    UserDefaults.standard.removeObject(forKey: "relationshipStartDateISO")
                    let cleanupCompleted = await repository.processPendingCleanup()
                    cleanupNeedsRetry = !cleanupCompleted
                    errorMessage = nil
                    statusMessage = cleanupCompleted
                        ? "Liên kết đã được hủy và dữ liệu chung đã được xóa."
                        : "Liên kết đã được hủy. Dữ liệu ảnh còn lại đang chờ xóa; bạn có thể thử lại."
                    return
                }
            } catch {
                // Keep the original mutation error when canonical state cannot be read.
            }
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func retrySharedDataCleanup() async {
        guard let repository else { return }
        isLoading = true
        defer { isLoading = false }
        cleanupNeedsRetry = !(await repository.processPendingCleanup())
        statusMessage = cleanupNeedsRetry
            ? "Chưa xóa hết dữ liệu ảnh. Yêu cầu thử lại vẫn được lưu."
            : "Dữ liệu chung đã được xóa hoàn tất."
    }
}


private struct CoupleLocationCard: View {
    let members: [CoupleMemberProfile]
    let currentUserID: UUID?
    private var currentMember: CoupleMemberProfile? {
        guard let currentUserID else { return nil }
        return members.first { $0.userID == currentUserID }
    }
    private var partnerMember: CoupleMemberProfile? {
        guard let currentUserID else { return nil }
        return members.first { $0.userID != currentUserID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Hai bạn đang ở đâu?", systemImage: "globe.asia.australia")
                .font(AppTypography.cardTitle).foregroundStyle(AppTheme.charcoal)
            TimelineView(.periodic(from: .now, by: 60)) { context in
                VStack(spacing: 12) {
                    ForEach(members) { member in memberRow(member, at: context.date) }
                    if let local = currentMember?.location, let partner = partnerMember?.location {
                        Divider().overlay(AppTheme.border)
                        VStack(alignment: .leading, spacing: 7) {
                            let km = ProfileLocationMetrics.distanceKilometers(from: local, to: partner)
                            Label("Cách nhau khoảng \(ProfileLocationMetrics.formattedDistance(km)) km",
                                  systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                .font(AppTypography.secondary.weight(.semibold)).foregroundStyle(AppTheme.burgundy)
                            Text("Ước tính đường chim bay từ vị trí cấp thành phố, không phải khoảng cách di chuyển.")
                                .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                            if let difference = ProfileLocationMetrics.timeDifferenceDescription(
                                localTimeZoneID: local.timeZoneID, partnerTimeZoneID: partner.timeZoneID, at: context.date
                            ) {
                                Text(difference).font(AppTypography.caption.weight(.medium)).foregroundStyle(AppTheme.charcoal)
                            }
                        }
                    } else {
                        Text("Cập nhật vị trí ở hồ sơ cá nhân của cả hai để xem khoảng cách và độ lệch giờ.")
                            .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                    }
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.ivory, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AppTheme.border, lineWidth: 0.8))
    }

    private func memberRow(_ member: CoupleMemberProfile, at date: Date) -> some View {
        let isCurrentUser = currentUserID.map { member.userID == $0 } ?? false
        return HStack(alignment: .top, spacing: 11) {
            Image(systemName: isCurrentUser ? "person.crop.circle.fill" : "heart.circle.fill")
                .font(.system(size: 28)).foregroundStyle(AppTheme.dustyRose)
            VStack(alignment: .leading, spacing: 4) {
                Text(isCurrentUser ? "Bạn" : "Người ấy")
                    .font(AppTypography.caption.weight(.semibold)).foregroundStyle(AppTheme.muted)
                Text(member.location?.displayName ?? "Chưa cập nhật vị trí")
                    .font(AppTypography.secondary.weight(.semibold)).foregroundStyle(AppTheme.charcoal)
                if let location = member.location {
                    HStack(spacing: 5) {
                        Text(location.timeZoneID)
                        Text("·")
                        Text(ProfileLocationMetrics.utcOffset(for: location.timeZoneID, at: date))
                    }
                    .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                    if let localTime = ProfileLocationMetrics.localTime(for: location.timeZoneID, at: date) {
                        Text("Giờ địa phương: \(localTime)")
                            .font(AppTypography.caption.weight(.medium)).foregroundStyle(AppTheme.burgundy)
                    }
                    if let updatedAt = location.updatedAt, let parsed = SharedSpaceDateCodec.parseTimestamp(updatedAt) {
                        Text("Cập nhật \(parsed.formatted(date: .abbreviated, time: .shortened))")
                            .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                    }
                } else {
                    Text("Vị trí chưa được chia sẻ").font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
