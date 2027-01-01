import PhotosUI
import SwiftUI
import UIKit

private struct LocalMoment: Identifiable {
    let id: UUID
    let authorUserID: UUID
    let authorName: String
    let imageData: Data
    let caption: String
    let place: String?
    let createdAt: Date
}

struct MomentsView: View {
    @EnvironmentObject private var backend: CloudflareBackend
    @StateObject private var camera = LiveCameraModel()
    @StateObject private var placeProvider = OneShotLocationProvider()
    @State private var profileDisplayName = ""
    @State private var profileAvatarImage: UIImage?
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var capturedImage: UIImage?
    @State private var caption = ""
    @State private var sharesPlace = false
    @State private var isFeedPresented = false
    @State private var isSending = false
    @State private var isLoadingFeed = false
    @State private var statusMessage: String?
    @State private var feedError: String?
    @State private var moments: [LocalMoment] = []
    @State private var pendingDeletionMomentID: UUID?
    @State private var isDeleteConfirmationPresented = false
    @State private var isDeletingMoment = false
    @State private var realtimeSubscription: SharedRealtimeSubscription?

    var body: some View {
        NavigationStack {
            Group {
                if let capturedImage {
                    photoReview(image: capturedImage)
                } else {
                    liveCamera
                }
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $isFeedPresented) {
                feedSheet
            }
            .task(id: backend.currentUserID) {
                let userID = backend.currentUserID
                profileDisplayName = UserDefaults.standard.string(forKey: LocalProfileStorage.displayNameKey(for: userID)) ?? ""
                profileAvatarImage = LocalProfileStorage.loadAvatar(for: userID)
                camera.start()
                await loadSharedMoments()
                await startRealtimeUpdates()
            }
            .onDisappear {
                camera.stop()
                Task {
                    await realtimeSubscription?.cancel()
                    realtimeSubscription = nil
                }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else {
                        await MainActor.run {
                            statusMessage = "Không thể mở ảnh này. Vui lòng thử lại."
                        }
                        return
                    }
                    await MainActor.run {
                        capturedImage = image
                        statusMessage = nil
                    }
                }
            }
            .onChange(of: capturedImage) { _, image in
                if image != nil {
                    camera.stop()
                } else if !isFeedPresented {
                    camera.start()
                }
            }
            .onChange(of: isFeedPresented) { _, isPresented in
                if isPresented {
                    camera.stop()
                } else if capturedImage == nil {
                    camera.start()
                }
            }
        }
        .tint(.white)
    }

    private var currentProfileName: String {
        LocalProfileStorage.normalizedDisplayName(profileDisplayName) ?? "Bạn"
    }

    private var sharedRepository: CloudflareSharedSpaceRepository? {
        guard backend.currentUserID != nil, let client = backend.client else { return nil }
        return CloudflareSharedSpaceRepository(client: client)
    }

    @MainActor
    private func loadSharedMoments() async {
        guard let repository = sharedRepository else {
            moments = []
            feedError = backend.isConfigured ? "Đăng nhập để xem khoảnh khắc đã đồng bộ." : "Máy chủ chưa được cấu hình. Ảnh chưa thể đồng bộ."
            return
        }
        isLoadingFeed = true
        defer { isLoadingFeed = false }
        do {
            moments = try await repository.fetchMoments().map {
                LocalMoment(id: $0.id, authorUserID: $0.authorUserID, authorName: $0.authorName,
                            imageData: $0.imageData, caption: $0.caption, place: $0.placeLabel, createdAt: $0.createdAt)
            }
            feedError = nil
        } catch {
            if let sharedError = error as? SharedSpaceRepositoryError,
               case .activeCoupleRequired = sharedError {
                moments = []
                await realtimeSubscription?.cancel()
                realtimeSubscription = nil
                feedError = "Không gian chung đã kết thúc. Hãy ghép đôi lại để chia sẻ Moments."
            } else {
                feedError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func startRealtimeUpdates() async {
        guard let repository = sharedRepository else { return }
        do {
            let coupleID = try await repository.activeCoupleID()
            realtimeSubscription = try await repository.subscribeToChanges(coupleID: coupleID) {
                Task { await loadSharedMoments() }
            }
        } catch {
            // Manual refresh remains available when realtime is unavailable.
        }
    }

    private var liveCamera: some View {
        ZStack {
            CameraPreview(session: camera.session)
                .ignoresSafeArea()

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.48), location: 0),
                    .init(color: .clear, location: 0.30),
                    .init(color: .clear, location: 0.62),
                    .init(color: .black.opacity(0.76), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                cameraHeader
                Spacer(minLength: 20)

                if let errorMessage = camera.errorMessage {
                    VStack(spacing: 9) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 25))
                        Text(errorMessage)
                            .font(AppTypography.secondary)
                            .multilineTextAlignment(.center)
                        Button("Thử mở camera") {
                            camera.start()
                        }
                        .font(AppTypography.caption.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(.white.opacity(0.18), in: Capsule())
                    }
                    .foregroundStyle(.white)
                    .padding(18)
                    .background(.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal, 28)
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(AppTypography.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.35), in: Capsule())
                        .padding(.top, 14)
                }

                Spacer(minLength: 24)
                cameraControls
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .background(Color.black)
        .ignoresSafeArea()
    }

    private var cameraHeader: some View {
        HStack(spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(red: 0.93, green: 0.65, blue: 0.72))

                VStack(alignment: .leading, spacing: 2) {
                    Text("KHOẢNH KHẮC")
                        .font(AppTypography.label)
                        .tracking(1.2)
                        .foregroundStyle(.white)

                    Text("Chỉ hai chúng mình")
                        .font(AppTypography.caption)
                        .foregroundStyle(.white.opacity(0.76))
                }
            }

            Spacer()

            Button {
                isFeedPresented = true
            } label: {
                Image(systemName: "square.stack")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.28), in: Circle())
            }
            .accessibilityLabel("Xem ảnh của hai bạn")

            Button {
                camera.toggleFlash()
            } label: {
                Image(systemName: camera.flashEnabled ? "bolt.fill" : "bolt.slash")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(camera.hasFlash ? .white : .white.opacity(0.4))
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.28), in: Circle())
            }
            .disabled(!camera.hasFlash)
            .accessibilityLabel(camera.flashEnabled ? "Tắt đèn flash" : "Bật đèn flash")
        }
    }

    private var cameraControls: some View {
        HStack(alignment: .center) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(.black.opacity(0.30), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.4), lineWidth: 1))
            }
            .accessibilityLabel("Chọn ảnh từ thư viện")

            Spacer()

            Button {
                camera.capture { image in
                    guard let image else {
                        statusMessage = "Chưa chụp được ảnh. Vui lòng thử lại."
                        return
                    }
                    capturedImage = image
                    caption = ""
                    sharesPlace = false
                    placeProvider.clear()
                    statusMessage = nil
                }
            } label: {
                Circle()
                    .fill(.white)
                    .frame(width: 66, height: 66)
                    .overlay(Circle().stroke(.white.opacity(0.72), lineWidth: 5).padding(-7))
                    .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .disabled(!camera.isReady)
            .opacity(camera.isReady ? 1 : 0.55)
            .accessibilityLabel("Chụp khoảnh khắc")

            Spacer()

            Button {
                camera.switchCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(.black.opacity(0.30), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.4), lineWidth: 1))
            }
            .accessibilityLabel("Đổi camera trước và sau")
        }
        .padding(.horizontal, 5)
    }

    private func photoReview(image: UIImage) -> some View {
        ZStack {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()

            LinearGradient(
                colors: [.black.opacity(0.35), .clear, .black.opacity(0.82)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button {
                        discardPhoto()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.black.opacity(0.32), in: Circle())
                    }
                    .accessibilityLabel("Chụp lại")

                    Spacer()

                    Label("CHỈ HAI CHÚNG MÌNH", systemImage: "lock.fill")
                        .font(AppTypography.label)
                        .tracking(0.8)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.black.opacity(0.32), in: Capsule())
                }

                Spacer()

                VStack(alignment: .leading, spacing: 13) {
                    Text("Gửi cho người ấy")
                        .font(AppTypography.sectionTitle)
                        .foregroundStyle(.white)

                    TextField(
                        "",
                        text: $caption,
                        prompt: Text("Viết một dòng cho khoảnh khắc này…").foregroundColor(.white.opacity(0.72)),
                        axis: .vertical
                    )
                    .lineLimit(1...3)
                    .font(AppTypography.secondary)
                    .foregroundStyle(.white)
                    .padding(13)
                    .background(.black.opacity(0.30), in: RoundedRectangle(cornerRadius: 14))

                    Button {
                        sharesPlace.toggle()
                        if sharesPlace {
                            placeProvider.requestCurrentPlace()
                        } else {
                            placeProvider.clear()
                        }
                    } label: {
                        Label(
                            sharesPlace ? (placeProvider.placeLabel.isEmpty ? "Đang thêm địa điểm…" : placeProvider.placeLabel) : "Thêm địa điểm",
                            systemImage: "mappin.and.ellipse"
                        )
                        .font(AppTypography.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.92))
                    }

                    if let errorMessage = placeProvider.errorMessage, sharesPlace {
                        Text(errorMessage)
                            .font(AppTypography.caption)
                            .foregroundStyle(.white.opacity(0.85))
                    }

                    HStack(spacing: 12) {
                        Button("Chụp lại") {
                            discardPhoto()
                        }
                        .font(AppTypography.secondary.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(.white.opacity(0.18), in: Capsule())

                        Button(action: sendMoment) {
                            Group {
                                if isSending { ProgressView().tint(AppTheme.charcoal) }
                                else { Label("Gửi ảnh", systemImage: "paperplane.fill") }
                            }
                            .font(AppTypography.secondary.weight(.semibold))
                            .foregroundStyle(AppTheme.charcoal)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(.white, in: Capsule())
                        }
                        .disabled(isSending)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .background(Color.black)
        .ignoresSafeArea()
    }

    private var feedSheet: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    if isLoadingFeed && moments.isEmpty {
                        ProgressView("Đang tải khoảnh khắc…").tint(AppTheme.burgundy).padding(.top, 56)
                    } else if moments.isEmpty {
                        ContentUnavailableView("Chưa có ảnh nào", systemImage: "photo.on.rectangle.angled",
                            description: Text(feedError ?? "Những khoảnh khắc hai người gửi cho nhau sẽ xuất hiện tại đây."))
                            .padding(.top, 56)
                    } else {
                        ForEach(moments) { moment in momentCard(moment) }
                    }
                    if let feedError, !moments.isEmpty {
                        Text(feedError).font(AppTypography.caption).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                    Button { Task { await loadSharedMoments() } } label: {
                        Label("Làm mới", systemImage: "arrow.clockwise")
                            .font(AppTypography.caption.weight(.semibold)).foregroundStyle(AppTheme.burgundy)
                    }
                    .disabled(isLoadingFeed).padding(.top, 8)
                }
                .padding(18)
            }
            .background(AppTheme.ivory.ignoresSafeArea())
            .navigationTitle("Ảnh của hai bạn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { isFeedPresented = false }.foregroundStyle(AppTheme.burgundy)
                }
            }
        }
        .confirmationDialog(
            "Xóa khoảnh khắc này?",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Xóa khoảnh khắc", role: .destructive) {
                Task { await deleteSelectedMoment() }
            }
            Button("Hủy", role: .cancel) {
                pendingDeletionMomentID = nil
            }
        } message: {
            Text("Ảnh sẽ bị xóa khỏi không gian chung của hai bạn.")
        }
        .presentationDetents([.large])
    }

    private func momentCard(_ moment: LocalMoment) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                ProfileAvatarView(
                    image: moment.authorUserID == backend.currentUserID ? profileAvatarImage : nil,
                    displayName: moment.authorName, size: 32
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(moment.authorName).font(AppTypography.caption.weight(.semibold)).foregroundStyle(AppTheme.charcoal)
                    Text(moment.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                }
                Spacer()
                if moment.authorUserID == backend.currentUserID {
                    Button {
                        pendingDeletionMomentID = moment.id
                        isDeleteConfirmationPresented = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(AppTheme.muted)
                            .frame(width: 34, height: 34)
                            .contentShape(Circle())
                    }
                    .disabled(isDeletingMoment)
                    .accessibilityLabel("Xóa khoảnh khắc của bạn")
                } else {
                    Image(systemName: "heart").foregroundStyle(AppTheme.dustyRose)
                }
            }
            .padding(13)
            if let image = UIImage(data: moment.imageData) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(maxWidth: .infinity).frame(height: 300).clipped()
            }
            if !moment.caption.isEmpty || moment.place != nil {
                VStack(alignment: .leading, spacing: 7) {
                    if !moment.caption.isEmpty {
                        Text(moment.caption).font(AppTypography.secondary).foregroundStyle(AppTheme.charcoal)
                    }
                    if let place = moment.place, !place.isEmpty {
                        Label(place, systemImage: "mappin.and.ellipse")
                            .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(13)
            }
        }
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @MainActor
    private func deleteSelectedMoment() async {
        guard let momentID = pendingDeletionMomentID,
              let repository = sharedRepository else {
            pendingDeletionMomentID = nil
            return
        }
        isDeletingMoment = true
        defer {
            isDeletingMoment = false
            pendingDeletionMomentID = nil
        }
        do {
            try await repository.deleteMoment(momentID)
            moments.removeAll { $0.id == momentID }
            feedError = nil
        } catch {
            feedError = "Chưa xóa được khoảnh khắc: \(error.localizedDescription)"
        }
    }

    private func discardPhoto() {
        capturedImage = nil
        selectedPhotoItem = nil
        caption = ""
        sharesPlace = false
        placeProvider.clear()
        camera.start()
    }

    private func sendMoment() {
        guard let capturedImage, !isSending else { return }
        guard let repository = sharedRepository else {
            statusMessage = "Cần đăng nhập và cấu hình máy chủ trước khi gửi khoảnh khắc."
            return
        }
        let trimmedPlace = placeProvider.placeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = sharesPlace && !trimmedPlace.isEmpty ? trimmedPlace : nil
        isSending = true
        statusMessage = "Đang gửi khoảnh khắc…"
        Task { @MainActor in
            defer { isSending = false }
            do {
                try await repository.publishMoment(image: capturedImage, caption: caption,
                    placeLabel: place, locationShared: sharesPlace)
                self.capturedImage = nil
                selectedPhotoItem = nil
                caption = ""
                sharesPlace = false
                placeProvider.clear()
                statusMessage = "Đã gửi khoảnh khắc cho người thương."
                await loadSharedMoments()
                camera.start()
            } catch {
                statusMessage = "Chưa gửi được ảnh: \(error.localizedDescription)"
            }
        }
    }
}
