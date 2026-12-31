import PhotosUI
import SwiftUI
import UIKit

private struct LocalMoment: Identifiable {
    let id = UUID()
    let image: UIImage
    let caption: String
    let place: String?
    let createdAt = Date.now
}

struct MomentsView: View {
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var isCameraPresented = false
    @State private var caption = ""
    @StateObject private var placeProvider = OneShotLocationProvider()
    @State private var sharesPlace = false
    @State private var moments: [LocalMoment] = []
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    intro
                    composer
                    feed
                    privacyNote
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 34)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(AppTheme.ivory.ignoresSafeArea())
            .navigationTitle("Khoảnh khắc")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isCameraPresented) {
                CameraPicker(image: $selectedImage)
                    .ignoresSafeArea()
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
                        selectedImage = image
                        statusMessage = nil
                    }
                }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MỘT CHÚT HÔM NAY CỦA BẠN")
                .font(AppTypography.label)
                .tracking(1.8)
                .foregroundStyle(AppTheme.dustyRose)

            Text("Chia sẻ một khoảnh khắc\nđể người ấy thấy bạn.")
                .font(AppTypography.pageTitle)
                .foregroundStyle(AppTheme.charcoal)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)

            Text("Một tấm ảnh, vài dòng ngắn — chỉ dành cho hai người.")
                .font(AppTypography.secondary)
                .foregroundStyle(AppTheme.muted)
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("GỬI MỘT KHOẢNH KHẮC")
                    .font(AppTypography.label)
                    .tracking(1.4)
                    .foregroundStyle(AppTheme.muted)

                Spacer()

                Label("RIÊNG TƯ", systemImage: "lock.shield")
                    .font(AppTypography.caption.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(AppTheme.burgundy)
            }

            if let selectedImage {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: selectedImage)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 270)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                    Button {
                        self.selectedImage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(.black.opacity(0.65), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .accessibilityLabel("Bỏ ảnh đã chọn")
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        isCameraPresented = true
                    } label: {
                        captureChoice(
                            title: "Chụp ảnh",
                            subtitle: "Mở camera",
                            symbol: "camera"
                        )
                    }
                    .buttonStyle(.plain)

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        captureChoice(
                            title: "Thư viện",
                            subtitle: "Chọn một ảnh",
                            symbol: "photo.on.rectangle"
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Đang làm gì?")
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.muted)

                TextField("Ví dụ: Đang uống cà phê và nhớ bạn...", text: $caption, axis: .vertical)
                    .lineLimit(2...4)
                    .font(AppTypography.secondary)
                    .padding(12)
                    .background(AppTheme.ivory, in: RoundedRectangle(cornerRadius: 13))
                    .foregroundStyle(AppTheme.charcoal)
            }

            Toggle(isOn: $sharesPlace.animation(.easeInOut(duration: 0.2))) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Chia sẻ vị trí hiện tại", systemImage: "mappin.and.ellipse")
                        .font(AppTypography.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.charcoal)

                    Text("Chỉ lấy vị trí một lần cho ảnh này")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)
                }
            }
            .tint(AppTheme.burgundy)
            .onChange(of: sharesPlace) { _, enabled in
                if enabled {
                    placeProvider.requestCurrentPlace()
                } else {
                    placeProvider.clear()
                }
            }

            if sharesPlace {
                TextField("Tên địa điểm hoặc khu vực", text: $placeProvider.placeLabel)
                    .font(AppTypography.secondary)
                    .padding(12)
                    .background(AppTheme.ivory, in: RoundedRectangle(cornerRadius: 13))
                    .foregroundStyle(AppTheme.charcoal)

                if placeProvider.isLoading {
                    Label("Đang xác định địa điểm…", systemImage: "location")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)
                }

                if let errorMessage = placeProvider.errorMessage {
                    Text(errorMessage)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)
                }
            }

            Button(action: publishLocalMoment) {
                Label("Gửi khoảnh khắc", systemImage: "paperplane.fill")
                    .font(AppTypography.secondary.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        selectedImage == nil ? AppTheme.muted.opacity(0.45) : AppTheme.burgundy,
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .disabled(selectedImage == nil)

            if let statusMessage {
                Text(statusMessage)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppTheme.muted)
            }
        }
        .padding(16)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 0.8)
        }
        .shadow(color: AppTheme.charcoal.opacity(0.04), radius: 16, x: 0, y: 7)
    }

    private func captureChoice(title: String, subtitle: String, symbol: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(AppTheme.burgundy)

            Text(title)
                .font(AppTypography.caption.weight(.semibold))
                .foregroundStyle(AppTheme.charcoal)

            Text(subtitle)
                .font(AppTypography.caption)
                .foregroundStyle(AppTheme.muted)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 126)
        .background(AppTheme.ivory, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(AppTheme.border, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private var feed: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("DÒNG KHOẢNH KHẮC")
                    .font(AppTypography.label)
                    .tracking(1.5)
                    .foregroundStyle(AppTheme.muted)
                    .accessibilityAddTraits(.isHeader)

                Spacer()

                Text("\(moments.count) ảnh")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppTheme.muted)
            }

            if moments.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "camera")
                        .font(.system(size: 24, weight: .ultraLight))
                        .foregroundStyle(AppTheme.dustyRose)

                    Text("Chưa có khoảnh khắc nào")
                        .font(AppTypography.sectionTitle)
                        .foregroundStyle(AppTheme.charcoal)

                    Text("Bức ảnh đầu tiên sẽ bắt đầu dòng khoảnh khắc của hai người.")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
                .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 18))
            } else {
                ForEach(moments) { moment in
                    momentCard(moment)
                }
            }
        }
    }

    private func momentCard(_ moment: LocalMoment) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Text("B")
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(AppTheme.burgundy, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Bạn")
                        .font(AppTypography.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.charcoal)
                    Text(moment.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)
                }

                Spacer()

                Image(systemName: "heart")
                    .foregroundStyle(AppTheme.dustyRose)
            }
            .padding(12)

            Image(uiImage: moment.image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: 260)
                .clipped()

            VStack(alignment: .leading, spacing: 7) {
                if !moment.caption.isEmpty {
                    Text(moment.caption)
                        .font(AppTypography.secondary)
                        .foregroundStyle(AppTheme.charcoal)
                }

                if let place = moment.place, !place.isEmpty {
                    Label(place, systemImage: "mappin.and.ellipse")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppTheme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
        }
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var privacyNote: some View {
        Label(
            "Bản thử nghiệm chỉ lưu ảnh trong phiên ứng dụng này. Ảnh chưa được tải lên hoặc đồng bộ sang điện thoại người kia.",
            systemImage: "info.circle"
        )
        .font(AppTypography.caption)
        .foregroundStyle(AppTheme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func publishLocalMoment() {
        guard let selectedImage else { return }
        let trimmedPlace = placeProvider.placeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = sharesPlace && !trimmedPlace.isEmpty ? trimmedPlace : nil
        moments.insert(
            LocalMoment(
                image: selectedImage,
                caption: caption.trimmingCharacters(in: .whitespacesAndNewlines),
                place: place?.isEmpty == true ? nil : place
            ),
            at: 0
        )
        self.selectedImage = nil
        selectedPhotoItem = nil
        caption = ""
        placeProvider.clear()
        sharesPlace = false
        statusMessage = "Đã thêm vào dòng khoảnh khắc trên thiết bị này."
    }
}
