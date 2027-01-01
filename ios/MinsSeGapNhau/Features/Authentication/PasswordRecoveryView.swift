import SwiftUI

struct PasswordRecoveryView: View {
    @EnvironmentObject private var backend: CloudflareBackend

    @State private var password = ""
    @State private var confirmation = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var didUpdatePassword = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "lock.rotation")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(AppTheme.burgundy)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 28)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Đặt mật khẩu mới")
                        .font(AppTypography.sectionTitle)
                        .foregroundStyle(AppTheme.charcoal)
                    Text("Chọn một mật khẩu mới để tiếp tục sử dụng không gian riêng của hai người.")
                        .font(AppTypography.secondary)
                        .foregroundStyle(AppTheme.muted)
                }

                SecureField("Mật khẩu mới (ít nhất 8 ký tự)", text: $password)
                    .textContentType(.newPassword)
                    .textFieldStyle(.roundedBorder)
                SecureField("Nhập lại mật khẩu mới", text: $confirmation)
                    .textContentType(.newPassword)
                    .textFieldStyle(.roundedBorder)

                if let errorMessage {
                    Text(errorMessage)
                        .font(AppTypography.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if didUpdatePassword {
                    Label("Mật khẩu đã được cập nhật.", systemImage: "checkmark.circle.fill")
                        .font(AppTypography.secondary)
                        .foregroundStyle(AppTheme.burgundy)
                }

                Button {
                    Task { await updatePassword() }
                } label: {
                    HStack {
                        if isSubmitting { ProgressView().tint(.white) }
                        Text("Lưu mật khẩu mới")
                            .font(AppTypography.body.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(AppTheme.burgundy, in: Capsule())
                }
                .disabled(
                    isSubmitting
                    || !BackendInputValidator.isValidPassword(password)
                    || password != confirmation
                )

                Spacer()
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background(AppTheme.ivory.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @MainActor
    private func updatePassword() async {
        guard password == confirmation else {
            errorMessage = "Mật khẩu xác nhận không khớp."
            return
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            try await backend.updatePassword(password)
            didUpdatePassword = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
