import PhotosUI
import SwiftUI
import UIKit

struct AppTabView: View {
    private enum Tab: Hashable {
        case home
        case moments
        case anniversaries
        case history
        case couple
    }

    @State private var selection: Tab = .home

    var body: some View {
        TabView(selection: $selection) {
            CountdownView()
                .tabItem { Label("Nhà", systemImage: "house") }
                .tag(Tab.home)

            MomentsView()
                .tabItem { Label("Khoảnh khắc", systemImage: "camera") }
                .tag(Tab.moments)

            RelationshipMilestonesView()
                .tabItem { Label("Kỷ niệm", systemImage: "calendar.badge.heart") }
                .tag(Tab.anniversaries)

            HistoryPreviewView()
                .tabItem { Label("Lịch sử", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.history)

            CoupleProfilePreviewView()
                .tabItem { Label("Chúng mình", systemImage: "person.2") }
                .tag(Tab.couple)
        }
        .tint(AppTheme.burgundy)
    }
}

private struct HistoryPreviewView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Lịch sử của chúng mình",
                systemImage: "clock.arrow.circlepath",
                description: Text("Các lần đổi ngày gặp lại và ngày bắt đầu yêu sẽ xuất hiện sau khi kết nối dữ liệu chung.")
            )
            .navigationTitle("Lịch sử")
            .background(AppTheme.ivory)
        }
    }
}

private struct CoupleProfilePreviewView: View {
    @AppStorage(LocalProfileStorage.displayNameKey) private var displayName = ""
    @State private var avatarImage: UIImage?
    @State private var draftAvatarImage: UIImage?
    @State private var didChangeAvatar = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var draftName = ""
    @State private var isEditorPresented = false
    @State private var saveError: String?

    private var visibleName: String {
        LocalProfileStorage.normalizedDisplayName(displayName) ?? "Tên của bạn"
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    VStack(spacing: 13) {
                        ProfileAvatarView(
                            image: avatarImage,
                            displayName: visibleName,
                            size: 112
                        )

                        Text(visibleName)
                            .font(AppTypography.pageTitle)
                            .foregroundStyle(AppTheme.charcoal)
                            .accessibilityAddTraits(.isHeader)

                        Text("HỒ SƠ CÁ NHÂN")
                            .font(AppTypography.label)
                            .tracking(1.7)
                            .foregroundStyle(AppTheme.dustyRose)
                    }
                    .padding(.top, 30)

                    Button {
                        draftName = displayName
                        draftAvatarImage = avatarImage
                        didChangeAvatar = false
                        saveError = nil
                        isEditorPresented = true
                    } label: {
                        Label("Chỉnh sửa thông tin", systemImage: "pencil")
                            .font(AppTypography.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(AppTheme.burgundy, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)

                    NavigationLink {
                        PairingView()
                    } label: {
                        Label("Ghép đôi với người thương", systemImage: "person.2")
                            .font(AppTypography.body.weight(.semibold))
                            .foregroundStyle(AppTheme.burgundy)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(AppTheme.paper, in: Capsule())
                            .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)

                    VStack(alignment: .leading, spacing: 12) {
                        Label("Thông tin của bạn", systemImage: "person.crop.circle")
                            .font(AppTypography.cardTitle)
                            .foregroundStyle(AppTheme.charcoal)

                        HStack {
                            Text("Tên hiển thị")
                                .font(AppTypography.secondary)
                                .foregroundStyle(AppTheme.muted)
                            Spacer()
                            Text(visibleName)
                                .font(AppTypography.secondary.weight(.medium))
                                .foregroundStyle(AppTheme.charcoal)
                        }

                        Divider()
                            .overlay(AppTheme.border)

                        HStack {
                            Text("Ảnh đại diện")
                                .font(AppTypography.secondary)
                                .foregroundStyle(AppTheme.muted)
                            Spacer()
                            Text(avatarImage == nil ? "Chưa thiết lập" : "Đã thiết lập")
                                .font(AppTypography.secondary.weight(.medium))
                                .foregroundStyle(AppTheme.charcoal)
                        }
                    }
                    .padding(18)
                    .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 0.8)
                    }

                    Label(
                        "Hồ sơ hiện được lưu trên iPhone này. Đồng bộ với người kia sẽ được bổ sung khi kết nối tài khoản.",
                        systemImage: "info.circle"
                    )
                    .font(AppTypography.caption)
                    .foregroundStyle(AppTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(AppTheme.ivory.ignoresSafeArea())
            .navigationTitle("Chúng mình")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                avatarImage = LocalProfileStorage.loadAvatar()
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                Task { @MainActor in
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self),
                              let image = UIImage(data: data) else {
                            saveError = "Không thể mở ảnh này. Vui lòng chọn ảnh khác."
                            return
                        }
                        draftAvatarImage = image
                        didChangeAvatar = true
                        saveError = nil
                    } catch {
                        saveError = error.localizedDescription
                    }
                }
            }
            .sheet(isPresented: $isEditorPresented) {
                profileEditor
            }
        }
    }

    private var profileEditor: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    ProfileAvatarView(
                        image: draftAvatarImage,
                        displayName: draftName,
                        size: 112
                    )
                    .padding(.top, 18)

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label(
                            draftAvatarImage == nil ? "Chọn ảnh đại diện" : "Thay đổi ảnh đại diện",
                            systemImage: "photo"
                        )
                        .font(AppTypography.secondary.weight(.semibold))
                        .foregroundStyle(AppTheme.burgundy)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tên hiển thị")
                            .font(AppTypography.label)
                            .foregroundStyle(AppTheme.muted)

                        TextField("Nhập tên của bạn", text: $draftName)
                            .font(AppTypography.body)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .padding(15)
                            .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 14))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(AppTheme.border, lineWidth: 0.8)
                            }
                            .onChange(of: draftName) { _, newValue in
                                if newValue.count > 40 {
                                    draftName = String(newValue.prefix(40))
                                }
                            }

                        Text("Tối đa 40 ký tự.")
                            .font(AppTypography.caption)
                            .foregroundStyle(AppTheme.muted)
                    }

                    if draftAvatarImage != nil {
                        Button(role: .destructive) {
                            draftAvatarImage = nil
                            didChangeAvatar = true
                            selectedPhotoItem = nil
                            saveError = nil
                        } label: {
                            Label("Xóa ảnh đại diện", systemImage: "trash")
                                .font(AppTypography.secondary)
                        }
                    }

                    if let saveError {
                        Text(saveError)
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
            .navigationTitle("Chỉnh sửa hồ sơ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") {
                        isEditorPresented = false
                        selectedPhotoItem = nil
                        draftAvatarImage = avatarImage
                        didChangeAvatar = false
                        saveError = nil
                    }
                    .tint(AppTheme.muted)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu") {
                        guard let normalizedName = LocalProfileStorage.normalizedDisplayName(draftName) else {
                            saveError = "Vui lòng nhập tên hiển thị."
                            return
                        }
                        do {
                            if didChangeAvatar {
                                if let draftAvatarImage {
                                    try LocalProfileStorage.saveAvatar(draftAvatarImage)
                                } else {
                                    try LocalProfileStorage.removeAvatar()
                                }
                            }
                            displayName = normalizedName
                            avatarImage = LocalProfileStorage.loadAvatar()
                            isEditorPresented = false
                            selectedPhotoItem = nil
                            didChangeAvatar = false
                            saveError = nil
                        } catch {
                            saveError = error.localizedDescription
                        }
                    }
                    .fontWeight(.semibold)
                    .tint(AppTheme.burgundy)
                    .disabled(LocalProfileStorage.normalizedDisplayName(draftName) == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
