import SwiftUI

struct AuthenticationView: View {
    @EnvironmentObject private var backend: SupabaseBackend

    @State private var email = ""
    @State private var verificationCode = ""
    @State private var codeWasSent = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 24)

                Image(systemName: "heart.circle")
                    .font(.system(size: 58, weight: .ultraLight))
                    .foregroundStyle(AppTheme.burgundy)

                VStack(spacing: 8) {
                    Text("Mình Sẽ Gặp Nhau")
                        .font(AppTypography.display)
                        .foregroundStyle(AppTheme.charcoal)

                    Text("Đăng nhập để kết nối không gian riêng của hai người.")
                        .font(AppTypography.secondary)
                        .foregroundStyle(AppTheme.muted)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Email")
                        .font(AppTypography.label)
                        .foregroundStyle(AppTheme.muted)

                    TextField("you@example.com", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(AppTypography.body)
                        .padding(15)
                        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(AppTheme.border, lineWidth: 1)
                        }

                    if codeWasSent {
                        Text("Mã xác minh")
                            .font(AppTypography.label)
                            .foregroundStyle(AppTheme.muted)
                            .padding(.top, 6)

                        TextField("Nhập mã trong email", text: $verificationCode)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .font(AppTypography.body.monospacedDigit())
                            .padding(15)
                            .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 14))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(AppTheme.border, lineWidth: 1)
                            }
                    }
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

                Button(action: submit) {
                    HStack(spacing: 9) {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(codeWasSent ? "Xác minh và tiếp tục" : "Gửi mã xác minh")
                            .font(AppTypography.body.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(AppTheme.burgundy, in: Capsule())
                }
                .disabled(isSubmitting || !isEmailValid || (codeWasSent && verificationCode.isEmpty))

                if codeWasSent {
                    Button("Gửi lại mã") {
                        Task { await sendCode() }
                    }
                    .font(AppTypography.secondary.weight(.medium))
                    .foregroundStyle(AppTheme.burgundy)
                    .disabled(isSubmitting)
                }

                Spacer(minLength: 24)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background(AppTheme.ivory.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var isEmailValid: Bool {
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.contains("@") && normalized.count <= 254
    }

    private func submit() {
        Task {
            if codeWasSent {
                await verifyCode()
            } else {
                await sendCode()
            }
        }
    }

    @MainActor
    private func sendCode() async {
        isSubmitting = true
        errorMessage = nil
        statusMessage = nil
        defer { isSubmitting = false }

        do {
            try await backend.sendEmailCode(to: email)
            codeWasSent = true
            statusMessage = "Mã xác minh đã được gửi đến email của bạn."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func verifyCode() async {
        isSubmitting = true
        errorMessage = nil
        statusMessage = nil
        defer { isSubmitting = false }

        do {
            try await backend.verifyEmailCode(email: email, code: verificationCode)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
