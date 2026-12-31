import SwiftUI

struct CountdownView: View {
    @State private var isDatePickerPresented = false
    @State private var selectedDate = Calendar.current.date(
        byAdding: .day,
        value: 30,
        to: .now
    ) ?? .now
    @State private var localDraftDate: Date?

    private var activeDate: Date? { localDraftDate }

    var body: some View {
        ZStack {
            AppTheme.ivory.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 28) {
                    header

                    VStack(spacing: 10) {
                        Text("MÌNH SẼ GẶP NHAU")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .tracking(3.2)
                            .foregroundStyle(AppTheme.dustyRose)

                        Text("Một ngày gần hơn\nmỗi khi mình nhớ nhau.")
                            .font(.system(size: 31, weight: .regular, design: .serif))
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
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 17)
                        .background(AppTheme.burgundy, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)

                    Text("Hai người, một ngày hẹn.")
                        .font(.system(size: 13, weight: .regular, design: .serif))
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
                .font(.system(size: 9, weight: .medium))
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
                            .font(.system(size: 10, weight: .semibold))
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
                        .font(.system(size: 13, weight: .medium, design: .serif))
                        .foregroundStyle(AppTheme.charcoal)
                        .multilineTextAlignment(.center)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "calendar heart")
                        .font(.system(size: 30, weight: .ultraLight))
                        .foregroundStyle(AppTheme.dustyRose)
                    Text("Ngày hẹn của chúng mình")
                        .font(.system(size: 20, weight: .regular, design: .serif))
                        .foregroundStyle(AppTheme.charcoal)
                    Text("Chọn ngày hai người sẽ gặp lại.")
                        .font(.system(size: 13))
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
            .font(.system(size: 22, weight: .light, design: .serif))
            .foregroundStyle(AppTheme.dustyRose.opacity(0.7))
            .padding(.horizontal, 2)
    }

    private func countUnit(value: Int, label: String) -> some View {
        VStack(spacing: 7) {
            Text(value.formatted(.number.precision(.integerLength(2...))))
                .font(.system(size: 27, weight: .regular, design: .serif))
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

                Text("Bản hiện tại chỉ lưu bản nháp trên thiết bị. Đồng bộ giữa hai người sẽ được nối ở bước backend.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(22)
            .background(AppTheme.ivory.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { isDatePickerPresented = false }
                        .tint(AppTheme.burgundy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu tạm") {
                        localDraftDate = selectedDate
                        isDatePickerPresented = false
                    }
                    .fontWeight(.semibold)
                    .tint(AppTheme.burgundy)
                }
            }
        }
    }
}
