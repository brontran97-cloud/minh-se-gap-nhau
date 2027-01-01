import AuthenticationServices
import CryptoKit
import Security
import SwiftUI

struct AuthenticationView: View {
    @EnvironmentObject private var backend: CloudflareBackend

    @State private var isEmailFlowPresented = false
    @State private var isSubmitting = false
    @State private var rawNonce: String?
    @State private var errorMessage: String?
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 26) {
                    Spacer(minLength: 28)

                    VStack(spacing: 18) {
                        ZStack {
                            Circle()
                                .fill(AppTheme.dustyRose.opacity(0.12))
                                .frame(width: 112, height: 112)
                            Image(systemName: "heart.fill")
                                .font(.system(size: 38, weight: .light))
                                .foregroundStyle(AppTheme.burgundy)
                            Image(systemName: "sparkle")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(AppTheme.dustyRose)
                                .offset(x: 38, y: -36)
                        }

                        VStack(spacing: 12) {
                            Text("Có những khoảng cách\nchỉ cần một nơi để nhớ.")
                                .font(AppTypography.display)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(AppTheme.charcoal)
                                .fixedSize(horizontal: false, vertical: true)

                            Text("Dù hôm nay chưa thể ở cạnh nhau, hai bạn vẫn có thể cùng đếm ngày gặp lại, lưu giữ từng khoảnh khắc và viết tiếp câu chuyện của riêng mình.")
                                .font(AppTypography.secondary)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(AppTheme.muted)
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 8)

                    VStack(spacing: 13) {
                        SignInWithAppleButton(.signIn) { request in
                            do {
                                let nonce = try Self.randomNonce()
                                rawNonce = nonce
                                request.requestedScopes = [.fullName, .email]
                                request.nonce = Self.sha256(nonce)
                            } catch {
                                errorMessage = "Không thể khởi tạo đăng nhập Apple. Vui lòng thử lại."
                            }
                        } onCompletion: { result in
                            Task { await handleAppleAuthorization(result) }
                        }
                        .signInWithAppleButtonStyle(.black)
                        .frame(height: 54)
                        .clipShape(Capsule())
                        .disabled(isSubmitting)

                        Button {
                            Task { await signInWithGoogle() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "g.circle.fill")
                                    .font(.system(size: 19, weight: .medium))
                                Text("Tiếp tục với Google")
                                    .font(AppTypography.body.weight(.semibold))
                            }
                            .foregroundStyle(AppTheme.charcoal)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(AppTheme.paper, in: Capsule())
                            .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSubmitting)

                        Button {
                            isEmailFlowPresented = true
                        } label: {
                            Text("Đăng nhập hoặc tạo tài khoản bằng email")
                                .font(AppTypography.secondary.weight(.semibold))
                                .foregroundStyle(AppTheme.burgundy)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                        }
                        .disabled(isSubmitting)
                    }

                    if isSubmitting {
                        ProgressView("Đang kết nối…")
                            .font(AppTypography.caption)
                            .tint(AppTheme.burgundy)
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(AppTypography.caption)
                            .foregroundStyle(AppTheme.burgundy)
                            .multilineTextAlignment(.center)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(AppTypography.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("Một không gian riêng tư. Chỉ dành cho hai người.")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)

                    Spacer(minLength: 28)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(AppTheme.ivory.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $isEmailFlowPresented) {
                EmailAuthenticationSheet()
                    .environmentObject(backend)
            }
        }
    }

    @MainActor
    private func signInWithGoogle() async {
        isSubmitting = true
        errorMessage = nil
        statusMessage = nil
        defer { isSubmitting = false }
        do {
            try await backend.signInWithGoogle()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func handleAppleAuthorization(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            errorMessage = error.localizedDescription
        case .success(let authorization):
            guard
                let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let identityToken = credential.identityToken,
                let token = String(data: identityToken, encoding: .utf8),
                let nonce = rawNonce
            else {
                errorMessage = "Không nhận được thông tin đăng nhập Apple hợp lệ."
                return
            }

            isSubmitting = true
            errorMessage = nil
            defer {
                isSubmitting = false
                rawNonce = nil
            }

            do {
                try await backend.signInWithApple(idToken: token, nonce: nonce)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private static func randomNonce(length: Int = 32) throws -> String {
        precondition(length > 0)
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = [Character]()
        var remaining = length

        while remaining > 0 {
            var randomBytes = [UInt8](repeating: 0, count: 16)
            let status = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
            guard status == errSecSuccess else {
                throw BackendError.invalidIdentityToken
            }

            for byte in randomBytes where remaining > 0 {
                if Int(byte) < charset.count {
                    result.append(charset[Int(byte)])
                    remaining -= 1
                }
            }
        }
        return String(result)
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

private struct EmailAuthenticationSheet: View {
    @EnvironmentObject private var backend: CloudflareBackend
    @Environment(\.dismiss) private var dismiss

    private enum Mode {
        case signIn
        case signUp
        case resetPassword
    }

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(title)
                        .font(AppTypography.sectionTitle)
                        .foregroundStyle(AppTheme.charcoal)
                    Text(subtitle)
                        .font(AppTypography.secondary)
                        .foregroundStyle(AppTheme.muted)
                }

                Group {
                    TextField("Địa chỉ email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)

                    if mode != .resetPassword {
                        SecureField("Mật khẩu (ít nhất 8 ký tự)", text: $password)
                            .textContentType(mode == .signUp ? .newPassword : .password)
                            .textFieldStyle(.roundedBorder)
                    }

                    if mode == .signUp {
                        SecureField("Nhập lại mật khẩu", text: $confirmation)
                            .textContentType(.newPassword)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.burgundy)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(AppTypography.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: submit) {
                    HStack {
                        if isSubmitting { ProgressView().tint(.white) }
                        Text(primaryTitle)
                            .font(AppTypography.body.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(AppTheme.burgundy, in: Capsule())
                }
                .disabled(isSubmitting || !isEmailValid)

                if mode == .signIn {
                    Button("Quên mật khẩu?") { changeMode(.resetPassword) }
                        .font(AppTypography.secondary.weight(.medium))
                        .foregroundStyle(AppTheme.burgundy)
                        .frame(maxWidth: .infinity)
                }

                if mode != .resetPassword {
                    Button(mode == .signIn ? "Chưa có tài khoản? Tạo tài khoản" : "Đã có tài khoản? Đăng nhập") {
                        changeMode(mode == .signIn ? .signUp : .signIn)
                    }
                    .font(AppTypography.secondary.weight(.medium))
                    .foregroundStyle(AppTheme.burgundy)
                    .frame(maxWidth: .infinity)
                } else {
                    Button("Quay lại đăng nhập") { changeMode(.signIn) }
                        .font(AppTypography.secondary.weight(.medium))
                        .foregroundStyle(AppTheme.burgundy)
                        .frame(maxWidth: .infinity)
                }

                Spacer()
            }
            .padding(24)
            .background(AppTheme.ivory.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .tint(AppTheme.burgundy)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var title: String {
        switch mode {
        case .signIn: "Chào mừng bạn trở lại"
        case .signUp: "Tạo tài khoản riêng"
        case .resetPassword: "Khôi phục mật khẩu"
        }
    }

    private var subtitle: String {
        switch mode {
        case .signIn: "Đăng nhập để trở về không gian của hai người."
        case .signUp: "Mỗi người có tài khoản, tên và ảnh đại diện riêng."
        case .resetPassword: "Chúng mình sẽ gửi hướng dẫn đặt lại mật khẩu đến email của bạn."
        }
    }

    private var primaryTitle: String {
        switch mode {
        case .signIn: "Đăng nhập"
        case .signUp: "Tạo tài khoản"
        case .resetPassword: "Gửi liên kết khôi phục"
        }
    }

    private var isEmailValid: Bool {
        BackendInputValidator.normalizedEmail(email) != nil
    }

    private func changeMode(_ newMode: Mode) {
        mode = newMode
        password = ""
        confirmation = ""
        errorMessage = nil
        statusMessage = nil
    }

    private func submit() {
        Task {
            isSubmitting = true
            errorMessage = nil
            statusMessage = nil
            defer { isSubmitting = false }

            do {
                switch mode {
                case .signIn:
                    try await backend.signInWithPassword(email: email, password: password)
                    dismiss()
                case .signUp:
                    guard BackendInputValidator.isValidPassword(password) else {
                        throw BackendError.invalidPassword
                    }
                    guard password == confirmation else {
                        throw EmailAuthenticationError.passwordMismatch
                    }
                    try await backend.createAccount(email: email, password: password)
                    statusMessage = "Nếu địa chỉ email này đủ điều kiện đăng ký, hướng dẫn xác minh sẽ được gửi đến hộp thư."
                    mode = .signIn
                    password = ""
                    confirmation = ""
                case .resetPassword:
                    try await backend.sendPasswordReset(to: email)
                    statusMessage = "Nếu email tồn tại, hướng dẫn khôi phục sẽ được gửi đến hộp thư của bạn."
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private enum EmailAuthenticationError: LocalizedError {
    case passwordMismatch

    var errorDescription: String? {
        "Mật khẩu xác nhận không khớp."
    }
}
