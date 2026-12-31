import SwiftUI
import UIKit

struct PairingView: View {
    @EnvironmentObject private var backend: SupabaseBackend

    @State private var membership: CoupleMembership?
    @State private var invitation: PairingInvitation?
    @State private var inviteToken = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?

    private var repository: SupabasePairingRepository? {
        backend.client.map { SupabasePairingRepository(client: $0) }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                intro

                if backend.client == nil {
                    localOnlyNotice
                } else if isLoading && membership == nil {
                    ProgressView()
                        .tint(AppTheme.burgundy)
                        .padding(.vertical, 24)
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
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(AppTheme.burgundy)
                }
                .disabled(isLoading || backend.client == nil)
                .accessibilityLabel("Làm mới trạng thái ghép đôi")
            }
        }
        .task {
            await refreshMembership()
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

            Text("Chỉ hai tài khoản được ghép đôi mới có thể xem dữ liệu chung.")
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

            Text("Ứng dụng vẫn hoạt động trên iPhone này. Ghép đôi và đồng bộ giữa hai người sẽ khả dụng sau khi cấu hình Supabase.")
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
            .disabled(isLoading)

            HStack(spacing: 12) {
                Rectangle().fill(AppTheme.border).frame(height: 1)
                Text("HOẶC")
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.muted)
                Rectangle().fill(AppTheme.border).frame(height: 1)
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 9) {
                Text("Mã mời từ người ấy")
                    .font(AppTypography.label)
                    .foregroundStyle(AppTheme.muted)

                TextField("Dán mã ghép đôi", text: $inviteToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
                    .padding(15)
                    .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(AppTheme.border, lineWidth: 1)
                    }

                Button {
                    Task { await joinPrivateSpace() }
                } label: {
                    Label("Tham gia không gian", systemImage: "person.2")
                        .font(AppTypography.body.weight(.semibold))
                        .foregroundStyle(AppTheme.burgundy)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AppTheme.paper, in: Capsule())
                        .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
                }
                .disabled(isLoading || inviteToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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

                Text("Không gian riêng đã có đủ hai thành viên.")
                    .font(AppTypography.secondary)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)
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

                Text("Chia sẻ mã mời này với đúng một người. Mã chỉ dùng được một lần và hết hạn sau 24 giờ.")
                    .font(AppTypography.secondary)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)

                if let invitation {
                    Text(invitation.token)
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .foregroundStyle(AppTheme.burgundy)
                        .tracking(1.1)
                        .textSelection(.enabled)
                        .padding(15)
                        .frame(maxWidth: .infinity)
                        .background(AppTheme.ivory, in: RoundedRectangle(cornerRadius: 14))

                    Text("Hết hạn: \(invitation.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)

                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = invitation.token
                            statusMessage = "Đã sao chép mã mời."
                        } label: {
                            Label("Sao chép", systemImage: "doc.on.doc")
                                .font(AppTypography.secondary.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(AppTheme.burgundy, in: Capsule())
                        }

                        ShareLink(item: invitation.token) {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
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
                    Text(invitation == nil ? "Tạo mã mời" : "Tạo mã mời mới")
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
            if membership?.memberCount != 1 {
                invitation = nil
            }
        } catch {
            errorMessage = error.localizedDescription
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
            _ = try await repository.createCouple()
            membership = try await repository.currentMembership()
            invitation = try await repository.createInvitation()
            statusMessage = "Không gian riêng đã được tạo."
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
            statusMessage = "Mã mời đã sẵn sàng để chia sẻ."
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
            invitation = nil
            inviteToken = ""
            statusMessage = "Bạn đã tham gia không gian riêng."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
