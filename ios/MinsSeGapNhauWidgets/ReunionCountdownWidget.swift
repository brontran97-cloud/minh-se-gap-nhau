import SwiftUI
import WidgetKit

private struct ReunionEntry: TimelineEntry {
    let date: Date
    let reunionDate: Date?
}

private struct ReunionProvider: TimelineProvider {
    private let appGroupIdentifier = "group.vn.brontran.minhsegapnhau"
    private let reunionDateKey = "reunionDate"

    func placeholder(in context: Context) -> ReunionEntry {
        ReunionEntry(
            date: .now,
            reunionDate: Calendar.current.date(byAdding: .day, value: 12, to: .now)
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ReunionEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ReunionEntry>) -> Void) {
        let entry = loadEntry()
        let refreshDate = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(refreshDate)))
    }

    private func loadEntry() -> ReunionEntry {
        let defaults = UserDefaults(suiteName: appGroupIdentifier)
        return ReunionEntry(date: .now, reunionDate: defaults?.object(forKey: reunionDateKey) as? Date)
    }
}

struct ReunionCountdownWidgetView: View {
    let entry: ReunionEntry

    var body: some View {
        ZStack {
            Color(red: 0.992, green: 0.979, blue: 0.958)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 9))
                    Text("MÌNH SẼ GẶP NHAU")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.2)
                }
                .foregroundStyle(Color(red: 0.55, green: 0.25, blue: 0.29))

                Spacer(minLength: 2)

                if let reunionDate = entry.reunionDate {
                    Text(reunionDate, style: .timer)
                        .font(.system(size: 25, weight: .regular, design: .serif))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 0.35, green: 0.10, blue: 0.16))
                        .minimumScaleFactor(0.65)
                        .lineLimit(1)

                    Text(reunionDate.formatted(
                        .dateTime.locale(Locale(identifier: "vi_VN")).day().month(.abbreviated).year()
                    ))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(red: 0.48, green: 0.43, blue: 0.40))
                } else {
                    Text("Ngày hẹn đang chờ")
                        .font(.system(size: 16, weight: .regular, design: .serif))
                        .foregroundStyle(Color(red: 0.35, green: 0.10, blue: 0.16))
                    Text("Mở ứng dụng để thiết lập")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .containerBackground(.clear, for: .widget)
    }
}

struct ReunionCountdownWidget: Widget {
    let kind = "ReunionCountdownWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ReunionProvider()) { entry in
            ReunionCountdownWidgetView(entry: entry)
        }
        .configurationDisplayName("Ngày mình gặp nhau")
        .description("Đếm ngược đến ngày hai người gặp lại.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

@main
struct MinsSeGapNhauWidgetBundle: WidgetBundle {
    var body: some Widget {
        ReunionCountdownWidget()
    }
}
