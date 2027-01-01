import Foundation
import PhotosUI
import SwiftUI
import UIKit

struct ProfileView: View {
    @EnvironmentObject private var backend: CloudflareBackend
    @State private var displayName = ""
    @State private var avatarImage: UIImage?
    @State private var draftAvatarImage: UIImage?
    @State private var didChangeAvatar = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var draftName = ""
    @State private var isEditorPresented = false
    @State private var isSaving = false
    @State private var isRemoteSyncing = false
    @State private var hasRemoteProfileRecord = false
    @State private var syncStatus = "Hồ sơ đang được lưu trên iPhone này."
    @State private var saveError: String?
    @State private var profileLocation: ProfileLocation?
    @State private var isLocationEditorPresented = false
    @State private var isLocationSaving = false
    @State private var locationError: String?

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

                    locationCard

                    if case .signedIn = backend.state {
                        Button(role: .destructive) {
                            Task { await signOut() }
                        } label: {
                            Label("Đăng xuất", systemImage: "rectangle.portrait.and.arrow.right")
                                .font(AppTypography.secondary.weight(.medium))
                                .foregroundStyle(AppTheme.muted)
                        }
                        .disabled(isSaving || isRemoteSyncing)
                    }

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
                        syncStatus,
                        systemImage: backend.isConfigured ? "arrow.triangle.2.circlepath.icloud" : "iphone"
                    )
                    .font(AppTypography.caption)
                    .foregroundStyle(AppTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)

                    if isRemoteSyncing {
                        ProgressView("Đang đồng bộ hồ sơ…")
                            .font(AppTypography.caption)
                            .tint(AppTheme.burgundy)
                    }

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
            .task(id: backend.currentUserID) {
                loadLocalProfile()
                await loadRemoteProfile()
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
            .sheet(isPresented: $isLocationEditorPresented) {
                ProfileLocationEditor(initialLocation: profileLocation) { selectedLocation in
                    Task { await saveProfileLocation(selectedLocation) }
                }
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
                        guard !isSaving else { return }
                        isEditorPresented = false
                        selectedPhotoItem = nil
                        draftAvatarImage = avatarImage
                        didChangeAvatar = false
                        saveError = nil
                    }
                    .tint(AppTheme.muted)
                    .disabled(isSaving)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu") {
                        Task { await saveProfile() }
                    }
                    .fontWeight(.semibold)
                    .tint(AppTheme.burgundy)
                    .disabled(
                        isSaving
                        || LocalProfileStorage.normalizedDisplayName(draftName) == nil
                    )
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    
    private var remoteRepository: CloudflareProfileRepository? {
        guard case .signedIn = backend.state,
              let client = backend.client else {
            return nil
        }
        return CloudflareProfileRepository(client: client)
    }

    private func loadLocalProfile() {
        let key = LocalProfileStorage.displayNameKey(for: backend.currentUserID)
        displayName = UserDefaults.standard.string(forKey: key) ?? ""
        avatarImage = LocalProfileStorage.loadAvatar(for: backend.currentUserID)
        profileLocation = nil
        hasRemoteProfileRecord = false
        saveError = nil
    }

    @MainActor
    private func loadRemoteProfile() async {
        guard let repository = remoteRepository else {
            hasRemoteProfileRecord = false
            syncStatus = backend.isConfigured
                ? "Đăng nhập để đồng bộ hồ sơ với tài khoản."
                : "Hồ sơ đang được lưu trên iPhone này."
            return
        }

        isRemoteSyncing = true
        defer { isRemoteSyncing = false }

        do {
            guard let remoteProfile = try await repository.fetchCurrentProfile() else {
                hasRemoteProfileRecord = false
                syncStatus = "Chưa có hồ sơ trên máy chủ. Lưu thông tin để đồng bộ."
                return
            }

            hasRemoteProfileRecord = true
            profileLocation = remoteProfile.location
            displayName = remoteProfile.displayName
            UserDefaults.standard.set(remoteProfile.displayName, forKey: LocalProfileStorage.displayNameKey(for: backend.currentUserID))

            guard let avatarKey = remoteProfile.avatarStorageKey else {
                avatarImage = nil
                _ = try? LocalProfileStorage.removeAvatar(for: backend.currentUserID)
                syncStatus = "Hồ sơ đã đồng bộ với tài khoản."
                return
            }

            let data = try await repository.downloadAvatarData(for: avatarKey)
            guard let image = UIImage(data: data) else { throw ProfileViewError.avatarDownloadFailed }

            avatarImage = image
            _ = try? LocalProfileStorage.saveAvatar(image, for: backend.currentUserID)
            syncStatus = "Hồ sơ đã đồng bộ với tài khoản."
        } catch {
            syncStatus = "Không thể tải hồ sơ mới. Bản lưu trên iPhone vẫn được giữ."
            saveError = error.localizedDescription
        }
    }

    @MainActor
    private func saveProfile() async {
        guard let normalizedName = LocalProfileStorage.normalizedDisplayName(draftName) else {
            saveError = "Vui lòng nhập tên hiển thị."
            return
        }

        isSaving = true
        saveError = nil
        defer { isSaving = false }

        if let repository = remoteRepository {
            do {
                let shouldUploadAvatar = didChangeAvatar
                    || (!hasRemoteProfileRecord && draftAvatarImage != nil)

                let avatarData: Data?
                if shouldUploadAvatar, let draftAvatarImage {
                    avatarData = try LocalProfileStorage.encodedJPEGData(for: draftAvatarImage)
                } else {
                    avatarData = nil
                }

                let savedProfile = try await repository.saveCurrentProfile(
                    displayName: normalizedName,
                    avatarJPEGData: avatarData,
                    removeAvatar: didChangeAvatar && draftAvatarImage == nil
                )

                displayName = savedProfile.displayName
                UserDefaults.standard.set(savedProfile.displayName, forKey: LocalProfileStorage.displayNameKey(for: backend.currentUserID))
                hasRemoteProfileRecord = true

                if shouldUploadAvatar || didChangeAvatar {
                    if let draftAvatarImage {
                        avatarImage = draftAvatarImage
                        do {
                            try LocalProfileStorage.saveAvatar(draftAvatarImage, for: backend.currentUserID)
                        } catch {
                            syncStatus = "Hồ sơ đã đồng bộ. Ảnh sẽ được tải lại từ máy chủ lần sau."
                        }
                    } else {
                        avatarImage = nil
                        _ = try? LocalProfileStorage.removeAvatar(for: backend.currentUserID)
                    }
                }

                if !syncStatus.contains("Hồ sơ đã đồng bộ") {
                    syncStatus = "Hồ sơ đã đồng bộ với tài khoản."
                }

                isEditorPresented = false
                selectedPhotoItem = nil
                didChangeAvatar = false
            } catch {
                saveError = error.localizedDescription
            }
            return
        }

        do {
            if didChangeAvatar {
                if let draftAvatarImage {
                    try LocalProfileStorage.saveAvatar(draftAvatarImage, for: backend.currentUserID)
                    avatarImage = draftAvatarImage
                } else {
                    try LocalProfileStorage.removeAvatar(for: backend.currentUserID)
                    avatarImage = nil
                }
            }

            displayName = normalizedName
            UserDefaults.standard.set(normalizedName, forKey: LocalProfileStorage.displayNameKey(for: backend.currentUserID))
            syncStatus = "Đã lưu trên iPhone này. Chưa kết nối máy chủ."
            isEditorPresented = false
            selectedPhotoItem = nil
            didChangeAvatar = false
        } catch {
            saveError = error.localizedDescription
        }
    }

    private var locationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Nơi bạn đang ở", systemImage: "location.circle")
                .font(AppTypography.cardTitle).foregroundStyle(AppTheme.charcoal)
            if let profileLocation {
                Text(profileLocation.displayName)
                    .font(AppTypography.secondary.weight(.semibold)).foregroundStyle(AppTheme.charcoal)
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                    Text("\(profileLocation.timeZoneID) · \(ProfileLocationMetrics.utcOffset(for: profileLocation.timeZoneID, at: .now))")
                }
                .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                if let updatedAt = profileLocation.updatedAt,
                   let date = SharedSpaceDateCodec.parseTimestamp(updatedAt) {
                    Text("Cập nhật lần cuối: \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                }
            } else {
                Text("Chưa thêm thành phố và quốc gia. Khi ghép đôi, người ấy có thể thấy địa điểm và múi giờ bạn chia sẻ.")
                    .font(AppTypography.secondary).foregroundStyle(AppTheme.muted)
            }
            Button {
                locationError = nil
                isLocationEditorPresented = true
            } label: {
                Label(profileLocation == nil ? "Thêm vị trí" : "Cập nhật vị trí", systemImage: "map")
                    .font(AppTypography.secondary.weight(.semibold)).foregroundStyle(AppTheme.burgundy)
            }
            .disabled(remoteRepository == nil || isLocationSaving)
            if profileLocation != nil {
                Button(role: .destructive) {
                    Task { await clearProfileLocation() }
                } label: {
                    Label("Gỡ vị trí đã chia sẻ", systemImage: "location.slash")
                        .font(AppTypography.caption.weight(.medium))
                }
                .disabled(remoteRepository == nil || isLocationSaving)
            }
            if remoteRepository == nil {
                Text("Cần đăng nhập và kết nối Cloudflare để chia sẻ vị trí với người thương.")
                    .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
            }
            if isLocationSaving {
                ProgressView("Đang cập nhật vị trí…")
                    .font(AppTypography.caption).tint(AppTheme.burgundy)
            }
            if let locationError {
                Text(locationError).font(AppTypography.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.border, lineWidth: 0.8)
        }
    }

    @MainActor
    private func saveProfileLocation(_ location: ProfileLocation) async {
        guard let repository = remoteRepository else {
            locationError = "Cần đăng nhập và kết nối máy chủ để chia sẻ vị trí."
            return
        }
        isLocationSaving = true
        locationError = nil
        defer { isLocationSaving = false }
        do {
            let saved = try await repository.saveLocation(location)
            profileLocation = saved.location
            syncStatus = "Vị trí đã được cập nhật và chia sẻ với người thương khi hai bạn ghép đôi."
        } catch {
            locationError = error.localizedDescription
        }
    }

    @MainActor
    private func clearProfileLocation() async {
        guard let repository = remoteRepository else { return }
        isLocationSaving = true
        locationError = nil
        defer { isLocationSaving = false }
        do {
            let saved = try await repository.clearLocation()
            profileLocation = saved.location
            syncStatus = "Đã gỡ vị trí khỏi hồ sơ."
        } catch {
            locationError = error.localizedDescription
        }
    }

    @MainActor
    private func signOut() async {
        do {
            try await backend.signOut()
        } catch {
            saveError = error.localizedDescription
        }
    }

}

private enum ProfileViewError: LocalizedError {
    case avatarDownloadFailed

    var errorDescription: String? {
        switch self {
        case .avatarDownloadFailed:
            return "Không thể tải ảnh đại diện từ máy chủ."
        }
    }
}
