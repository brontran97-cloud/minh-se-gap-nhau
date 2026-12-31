import SwiftUI

struct RelationshipMilestonesView: View {
    @EnvironmentObject private var backend: CloudflareBackend
    @State private var relationshipStartDateISO = ""
    @State private var selectedDate = Date.now
    @State private var isDatePickerPresented = false
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var realtimeSubscription: SharedRealtimeSubscription?

    private var sharedRepository: CloudflareSharedSpaceRepository? {
        guard backend.currentUserID != nil, let client = backend.client else { return nil }
        return CloudflareSharedSpaceRepository(client: client)
    }

    @MainActor
    private func loadSharedRelationshipDate() async {
        guard let repository = sharedRepository else {
            relationshipStartDateISO = ""
            saveError = backend.isConfigured ? "Đăng nhập để đồng bộ ngày bắt đầu yêu." : "Máy chủ chưa được cấu hình."
            return
        }
        do {
            relationshipStartDateISO = try await repository.fetchRelationshipStartDate() ?? ""
            saveError = nil
            if realtimeSubscription == nil {
                let coupleID = try await repository.activeCoupleID()
                realtimeSubscription = try await repository.subscribeToChanges(coupleID: coupleID) {
                    Task { await loadSharedRelationshipDate() }
                }
            }
        } catch {
            if let sharedError = error as? SharedSpaceRepositoryError,
               case .activeCoupleRequired = sharedError {
                relationshipStartDateISO = ""
                await realtimeSubscription?.cancel()
                realtimeSubscription = nil
                saveError = "Không gian chung đã kết thúc. Hãy ghép đôi lại để lưu ngày yêu."
            } else {
                saveError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func saveSharedRelationshipDate() async {
        guard let repository = sharedRepository else {
            saveError = "Cần đăng nhập và cấu hình máy chủ để lưu ngày yêu."
            return
        }
        let isoDate = RelationshipDateCalculator.isoDate(from: selectedDate)
        isSaving = true
        defer { isSaving = false }
        do {
            try await repository.saveRelationshipStartDate(isoDate)
            relationshipStartDateISO = isoDate
            saveError = nil
            isDatePickerPresented = false
        } catch { saveError = error.localizedDescription }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    intro

                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        if let duration = RelationshipDateCalculator.overview(
                            startDateISO: relationshipStartDateISO,
                            now: context.date
                        ) {
                            durationCard(duration)
                            milestoneList(duration)
                        } else {
                            emptyState
                        }
                    }

                    if let saveError {
                        Text(saveError).font(AppTypography.caption).foregroundStyle(.red)
                            .multilineTextAlignment(.center).padding(.horizontal, 10)
                    } else {
                        Text("Ngày bắt đầu yêu được lưu chung và đồng bộ trên thiết bị của cả hai.")
                            .font(AppTypography.secondary).foregroundStyle(AppTheme.muted)
                            .multilineTextAlignment(.center).padding(.horizontal, 10)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 32)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(AppTheme.ivory.ignoresSafeArea())
            .task(id: backend.currentUserID) { await loadSharedRelationshipDate() }
            .onDisappear {
                Task { await realtimeSubscription?.cancel(); realtimeSubscription = nil }
            }
            .navigationTitle("Kỷ niệm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        prepareDateEditor()
                    } label: {
                        Image(systemName: "calendar.badge.plus")
                            .foregroundStyle(AppTheme.burgundy)
                    }
                    .accessibilityLabel("Thiết lập ngày bắt đầu yêu")
                }
            }
            .sheet(isPresented: $isDatePickerPresented) {
                datePickerSheet
            }
        }
    }

    private var intro: some View {
        VStack(spacing: 8) {
            Image(systemName: "heart.circle")
                .font(.system(size: 30, weight: .ultraLight))
                .foregroundStyle(AppTheme.dustyRose)

            Text("Từng ngày bên nhau")
                .font(AppTypography.pageTitle)
                .foregroundStyle(AppTheme.charcoal)
                .accessibilityAddTraits(.isHeader)

            Text("Những cột mốc nhỏ trên hành trình của hai người.")
                .font(AppTypography.secondary)
                .foregroundStyle(AppTheme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.bottom, 4)
    }

    private func durationCard(_ duration: RelationshipDuration) -> some View {
        VStack(spacing: 18) {
            Text("CHÚNG MÌNH ĐÃ YÊU NHAU")
                .font(AppTypography.label)
                .tracking(2)
                .foregroundStyle(AppTheme.dustyRose)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                durationUnit(value: duration.years, label: "NĂM")
                durationUnit(value: duration.months, label: "THÁNG")
                durationUnit(value: duration.days, label: "NGÀY")
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(duration.totalDays.formatted())
                    .font(AppTypography.metric)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.burgundy)
                Text("ngày bên nhau")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppTheme.muted)
            }

            Button {
                prepareDateEditor()
            } label: {
                Label("Sửa ngày bắt đầu yêu", systemImage: "pencil")
                    .font(AppTypography.secondary.weight(.semibold))
                    .foregroundStyle(AppTheme.burgundy)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 25)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 25, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 25, style: .continuous)
                .stroke(AppTheme.burgundy.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: AppTheme.charcoal.opacity(0.05), radius: 18, x: 0, y: 9)
    }

    private func durationUnit(value: Int, label: String) -> some View {
        VStack(spacing: 6) {
            Text(value.formatted())
                .font(AppTypography.display)
                .monospacedDigit()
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

    private func milestoneList(_ duration: RelationshipDuration) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("CỘT MỐC TIẾP THEO")
                .font(AppTypography.label)
                .tracking(1.6)
                .foregroundStyle(AppTheme.muted)

            milestoneRow(
                icon: "calendar",
                title: "\(duration.completedMonths + 1) tháng bên nhau",
                date: duration.nextMonthlyAnniversary,
                tint: AppTheme.dustyRose
            )

            milestoneRow(
                icon: "heart.fill",
                title: "Tròn \(duration.nextAnniversaryYear) năm yêu nhau",
                date: duration.nextYearlyAnniversary,
                tint: AppTheme.burgundy
            )
        }
    }

    private func milestoneRow(
        icon: String,
        title: String,
        date: Date,
        tint: Color
    ) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(AppTypography.body)
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(AppTypography.secondary.weight(.medium))
                    .foregroundStyle(AppTheme.charcoal)

                Text(date.formatted(
                    .dateTime.locale(Locale(identifier: "vi_VN"))
                        .weekday(.wide).day().month(.wide).year()
                ))
                .font(AppTypography.caption)
                .foregroundStyle(AppTheme.muted)
            }

            Spacer(minLength: 0)

            Text("SẮP TỚI")
                .font(AppTypography.caption.weight(.semibold))
                .tracking(0.7)
                .foregroundStyle(AppTheme.muted)
        }
        .padding(13)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 0.8)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar.badge.heart")
                .font(.system(size: 34, weight: .ultraLight))
                .foregroundStyle(AppTheme.dustyRose)

            Text("Khi nào hai người bắt đầu yêu?")
                .font(AppTypography.sectionTitle)
                .foregroundStyle(AppTheme.charcoal)
                .multilineTextAlignment(.center)

            Text("Chọn ngày bắt đầu để xem đã bên nhau bao lâu và những kỷ niệm sắp tới.")
                .font(AppTypography.secondary)
                .foregroundStyle(AppTheme.muted)
                .multilineTextAlignment(.center)

            Button {
                prepareDateEditor()
            } label: {
                Label("Chọn ngày yêu", systemImage: "calendar")
                    .font(AppTypography.secondary.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(AppTheme.burgundy, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 3)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
    }

    private var datePickerSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                DatePicker(
                    "Ngày hai người bắt đầu yêu",
                    selection: $selectedDate,
                    in: ...Date.now,
                    displayedComponents: [.date]
                )
                .datePickerStyle(.graphical)
                .tint(AppTheme.burgundy)

                Text("Kỷ niệm tháng và năm được tính theo ngày lịch, với ngày cuối tháng thay thế khi tháng không có ngày tương ứng.")
                    .font(AppTypography.secondary)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .background(AppTheme.ivory.ignoresSafeArea())
            .navigationTitle("Ngày bắt đầu yêu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { isDatePickerPresented = false }
                        .tint(AppTheme.burgundy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await saveSharedRelationshipDate() }
                    } label: {
                        if isSaving { ProgressView().tint(AppTheme.burgundy) }
                        else { Text("Lưu và đồng bộ").fontWeight(.semibold) }
                    }
                    .tint(AppTheme.burgundy)
                    .disabled(isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func prepareDateEditor() {
        selectedDate = RelationshipDateCalculator.date(fromISODate: relationshipStartDateISO) ?? .now
        isDatePickerPresented = true
    }
}
