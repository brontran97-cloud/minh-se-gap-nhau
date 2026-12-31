import SwiftUI

struct RelationshipMilestonesView: View {
    @AppStorage("relationshipStartDateISO") private var relationshipStartDateISO = ""
    @State private var selectedDate = Date.now
    @State private var isDatePickerPresented = false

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

                    Text("Ngày bắt đầu hiện lưu trên thiết bị này. Đồng bộ giữa hai người sẽ được nối khi backend được triển khai.")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 32)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(AppTheme.ivory.ignoresSafeArea())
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
                .font(.system(size: 25, weight: .regular, design: .serif))
                .foregroundStyle(AppTheme.charcoal)

            Text("Những cột mốc nhỏ trên hành trình của hai người.")
                .font(.footnote)
                .foregroundStyle(AppTheme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.bottom, 4)
    }

    private func durationCard(_ duration: RelationshipDuration) -> some View {
        VStack(spacing: 18) {
            Text("CHÚNG MÌNH ĐÃ YÊU NHAU")
                .font(.system(size: 9, weight: .semibold))
                .tracking(2)
                .foregroundStyle(AppTheme.dustyRose)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                durationUnit(value: duration.years, label: "NĂM")
                durationUnit(value: duration.months, label: "THÁNG")
                durationUnit(value: duration.days, label: "NGÀY")
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(duration.totalDays.formatted())
                    .font(.system(size: 26, weight: .regular, design: .serif))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.burgundy)
                Text("ngày bên nhau")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.muted)
            }

            Button {
                prepareDateEditor()
            } label: {
                Label("Sửa ngày bắt đầu yêu", systemImage: "pencil")
                    .font(.system(size: 12, weight: .semibold))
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
                .font(.system(size: 37, weight: .regular, design: .serif))
                .monospacedDigit()
                .foregroundStyle(AppTheme.burgundy)
                .minimumScaleFactor(0.7)
                .lineLimit(1)

            Text(label)
                .font(.system(size: 8, weight: .semibold))
                .tracking(1.1)
                .foregroundStyle(AppTheme.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func milestoneList(_ duration: RelationshipDuration) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("CỘT MỐC TIẾP THEO")
                .font(.system(size: 9, weight: .semibold))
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
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .foregroundStyle(AppTheme.charcoal)

                Text(date.formatted(
                    .dateTime.locale(Locale(identifier: "vi_VN"))
                        .weekday(.wide).day().month(.wide).year()
                ))
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.muted)
            }

            Spacer(minLength: 0)

            Text("SẮP TỚI")
                .font(.system(size: 8, weight: .semibold))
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
                .font(.system(size: 19, weight: .regular, design: .serif))
                .foregroundStyle(AppTheme.charcoal)
                .multilineTextAlignment(.center)

            Text("Chọn ngày bắt đầu để xem đã bên nhau bao lâu và những kỷ niệm sắp tới.")
                .font(.footnote)
                .foregroundStyle(AppTheme.muted)
                .multilineTextAlignment(.center)

            Button {
                prepareDateEditor()
            } label: {
                Label("Chọn ngày yêu", systemImage: "calendar")
                    .font(.system(size: 14, weight: .semibold))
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
                    .font(.footnote)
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
                    Button("Lưu") {
                        relationshipStartDateISO = RelationshipDateCalculator.isoDate(from: selectedDate)
                        isDatePickerPresented = false
                    }
                    .fontWeight(.semibold)
                    .tint(AppTheme.burgundy)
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
