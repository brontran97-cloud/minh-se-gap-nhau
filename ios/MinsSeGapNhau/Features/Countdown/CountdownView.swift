import SwiftUI

struct CountdownView: View {
    @EnvironmentObject private var backend: CloudflareBackend
    @State private var isDatePickerPresented = false
    @State private var selectedDate = Calendar.current.date(byAdding: .day, value: 30, to: .now) ?? .now
    @State private var remoteDate: Date?
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var realtimeSubscription: SharedRealtimeSubscription?

    private var activeDate: Date? { remoteDate }
    private var sharedRepository: CloudflareSharedSpaceRepository? {
        guard backend.currentUserID != nil, let client = backend.client else { return nil }
        return CloudflareSharedSpaceRepository(client: client)
    }

    @MainActor
    private func loadSharedDate() async {
        guard let repository = sharedRepository else {
            remoteDate = nil
            saveError = backend.isConfigured ? "Đăng nhập để đồng bộ ngày gặp lại." : "Máy chủ chưa được cấu hình."
            return
        }
        do {
            remoteDate = try await repository.fetchReunionDate()
            if let remoteDate { selectedDate = remoteDate; WidgetSnapshotStore.saveConfirmedReunionDate(remoteDate) }
            else { WidgetSnapshotStore.clearReunionDate() }
            saveError = nil
            if realtimeSubscription == nil {
                let coupleID = try await repository.activeCoupleID()
                realtimeSubscription = try await repository.subscribeToChanges(coupleID: coupleID) {
                    Task { await loadSharedDate() }
                }
            }
        } catch {
            if let sharedError = error as? SharedSpaceRepositoryError,
               case .activeCoupleRequired = sharedError {
                remoteDate = nil
                WidgetSnapshotStore.clearReunionDate()
                await realtimeSubscription?.cancel()
                realtimeSubscription = nil
                saveError = "Không gian chung đã kết thúc. Hãy ghép đôi lại để đặt ngày gặp."
            } else {
                saveError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func saveSharedDate() async {
        guard let repository = sharedRepository else {
            saveError = "Cần đăng nhập và cấu hình máy chủ để lưu ngày gặp lại."
            return
        }
        guard selectedDate > .now else { saveError = "Ngày gặp lại phải ở tương lai."; return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await repository.saveReunionDate(selectedDate)
            remoteDate = selectedDate
            WidgetSnapshotStore.saveConfirmedReunionDate(selectedDate)
            saveError = nil
            isDatePickerPresented = false
        } catch { saveError = error.localizedDescription }
    }

    var body: some View {
        ZStack {
            AppTheme.ivory.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 28) {
                    header

                    VStack(spacing: 10) {
                        Text("MÌNH SẼ GẶP NHAU")
                            .font(AppTypography.label)
                            .tracking(3.2)
                            .foregroundStyle(AppTheme.dustyRose)

                        Text("Một ngày gần hơn\nmỗi khi mình nhớ nhau.")
                            .font(AppTypography.display)
                            .accessibilityAddTraits(.isHeader)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(AppTheme.charcoal)
                            .lineSpacing(4)
                    }
                    .padding(.top, 18)

                    countdownCard

                    Button {
                        isDatePickerPresented = true
                    } label: {
                        Label(
                            activeDate == nil ? "Chọn ngày gặp lại" : "Thay đổi ngày gặp lại",
                            systemImage: "calendar"
                        )
                        .font(AppTypography.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 17)
                        .background(AppTheme.burgundy, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)

                    if let saveError {
                        Text(saveError).font(AppTypography.caption).foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                    Text("Hai người, một ngày hẹn.")
                        .font(AppTypography.secondary.weight(.medium))
                        .italic()
                        .foregroundStyle(AppTheme.muted)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 25)
                .padding(.top, 20)
                .padding(.bottom, 36)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: backend.currentUserID) { await loadSharedDate() }
        .onDisappear {
            Task { await realtimeSubscription?.cancel(); realtimeSubscription = nil }
        }
        .sheet(isPresented: $isDatePickerPresented) {
            datePickerSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        HStack {
            Image(systemName: "sparkle")
                .font(.system(size: 16, weight: .light))
                .foregroundStyle(AppTheme.burgundy)
            Spacer()
            Text("OUR LITTLE PLACE")
                .font(AppTypography.label)
                .tracking(2.2)
                .foregroundStyle(AppTheme.muted)
            Spacer()
            Image(systemName: "heart")
                .font(.system(size: 16, weight: .light))
                .foregroundStyle(AppTheme.burgundy)
        }
        .padding(.top, 8)
    }

    private var countdownCard: some View {
        VStack(spacing: 18) {
            if let activeDate {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = max(0, Int(activeDate.timeIntervalSince(context.date)))
                    let days = remaining / 86_400
                    let hours = (remaining % 86_400) / 3_600
                    let minutes = (remaining % 3_600) / 60
                    let seconds = remaining % 60

                    VStack(spacing: 18) {
                        Text("CÒN LẠI")
                            .font(AppTypography.label)
                            .tracking(2.6)
                            .foregroundStyle(AppTheme.dustyRose)

                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            countUnit(value: days, label: "NGÀY")
                            separator
                            countUnit(value: hours, label: "GIỜ")
                            separator
                            countUnit(value: minutes, label: "PHÚT")
                            separator
                            countUnit(value: seconds, label: "GIÂY")
                        }
                        .monospacedDigit()

                        Text(activeDate.formatted(
                            .dateTime.locale(Locale(identifier: "vi_VN"))
                                .weekday(.wide).day().month(.wide).year()
                                .hour().minute()
                        ))
                        .font(AppTypography.secondary.weight(.medium))
                        .foregroundStyle(AppTheme.charcoal)
                        .multilineTextAlignment(.center)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.heart")
                        .font(.system(size: 30, weight: .ultraLight))
                        .foregroundStyle(AppTheme.dustyRose)
                    Text("Ngày hẹn của chúng mình")
                        .font(AppTypography.sectionTitle)
                        .foregroundStyle(AppTheme.charcoal)
                    Text("Chọn ngày hai người sẽ gặp lại.")
                        .font(AppTypography.secondary)
                        .foregroundStyle(AppTheme.muted)
                }
                .padding(.vertical, 18)
            }
        }
        .padding(.vertical, 30)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(AppTheme.burgundy.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: AppTheme.charcoal.opacity(0.06), radius: 24, x: 0, y: 12)
    }

    private var separator: some View {
        Text(":")
            .font(AppTypography.sectionTitle.weight(.light))
            .foregroundStyle(AppTheme.dustyRose.opacity(0.7))
            .padding(.horizontal, 2)
    }

    private func countUnit(value: Int, label: String) -> some View {
        VStack(spacing: 7) {
            Text(String(format: "%02d", value))
                .font(AppTypography.metric)
                .foregroundStyle(AppTheme.burgundy)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(label)
                .font(AppTypography.caption.weight(.semibold))
                .tracking(1.1)
                .foregroundStyle(AppTheme.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private var datePickerSheet: some View {
        NavigationStack {
            VStack(spacing: 20) {
                DatePicker(
                    "Ngày và giờ gặp lại",
                    selection: $selectedDate,
                    in: Date.now...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.graphical)
                .tint(AppTheme.burgundy)

                if let saveError {
                    Text(saveError).font(AppTypography.caption).foregroundStyle(.red).multilineTextAlignment(.center)
                } else {
                    Text("Ngày hẹn được lưu chung và tự đồng bộ trên thiết bị của cả hai.")
                        .font(AppTypography.secondary).foregroundStyle(AppTheme.muted).multilineTextAlignment(.center)
                }
            }
            .padding(22)
            .background(AppTheme.ivory.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { isDatePickerPresented = false }
                        .tint(AppTheme.burgundy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await saveSharedDate() }
                    } label: {
                        if isSaving { ProgressView().tint(AppTheme.burgundy) }
                        else { Text("Lưu và đồng bộ").fontWeight(.semibold) }
                    }
                    .tint(AppTheme.burgundy)
                    .disabled(isSaving)
                }
            }
        }
    }
}
