import Foundation

struct RelationshipDuration: Equatable {
    let totalDays: Int
    let years: Int
    let months: Int
    let days: Int
    let completedMonths: Int
    let nextMonthlyAnniversary: Date
    let nextYearlyAnniversary: Date
    let nextAnniversaryYear: Int
}

enum RelationshipDateCalculator {
    static func date(fromISODate value: String, calendar inputCalendar: Calendar = .current) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputCalendar.timeZone
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }

        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]

        guard let date = calendar.date(from: components) else { return nil }
        let normalized = calendar.dateComponents([.year, .month, .day], from: date)
        guard normalized.year == parts[0],
              normalized.month == parts[1],
              normalized.day == parts[2] else {
            return nil
        }
        return calendar.startOfDay(for: date)
    }

    static func isoDate(from date: Date, calendar inputCalendar: Calendar = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputCalendar.timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    static func overview(
        startDateISO: String,
        now: Date = .now,
        calendar inputCalendar: Calendar = .current
    ) -> RelationshipDuration? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputCalendar.timeZone

        guard let startDate = date(fromISODate: startDateISO, calendar: calendar) else {
            return nil
        }

        let start = calendar.startOfDay(for: startDate)
        let today = calendar.startOfDay(for: now)
        guard start <= today else { return nil }

        let totalDays = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        let startParts = calendar.dateComponents([.year, .month], from: start)
        let todayParts = calendar.dateComponents([.year, .month], from: today)

        guard let startYear = startParts.year,
              let startMonth = startParts.month,
              let todayYear = todayParts.year,
              let todayMonth = todayParts.month else {
            return nil
        }

        var completedMonths = (todayYear - startYear) * 12 + (todayMonth - startMonth)
        guard let monthCandidate = addingMonthsClamped(
            to: start,
            amount: completedMonths,
            calendar: calendar
        ) else {
            return nil
        }

        if monthCandidate > today {
            completedMonths -= 1
        }

        completedMonths = max(0, completedMonths)
        guard let lastMonthlyDate = addingMonthsClamped(
            to: start,
            amount: completedMonths,
            calendar: calendar
        ),
        let nextMonthlyDate = addingMonthsClamped(
            to: start,
            amount: completedMonths + 1,
            calendar: calendar
        ) else {
            return nil
        }

        let years = completedMonths / 12
        let months = completedMonths % 12
        let remainingDays = calendar.dateComponents(
            [.day],
            from: lastMonthlyDate,
            to: today
        ).day ?? 0

        let nextAnniversaryYear = years + 1
        guard let nextYearlyDate = addingMonthsClamped(
            to: start,
            amount: nextAnniversaryYear * 12,
            calendar: calendar
        ) else {
            return nil
        }

        return RelationshipDuration(
            totalDays: totalDays,
            years: years,
            months: months,
            days: remainingDays,
            completedMonths: completedMonths,
            nextMonthlyAnniversary: nextMonthlyDate,
            nextYearlyAnniversary: nextYearlyDate,
            nextAnniversaryYear: nextAnniversaryYear
        )
    }

    static func addingMonthsClamped(
        to date: Date,
        amount: Int,
        calendar inputCalendar: Calendar = .current
    ) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputCalendar.timeZone
        guard amount >= 0 else { return nil }
        let original = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = original.year,
              let month = original.month,
              let day = original.day else {
            return nil
        }

        let absoluteMonth = year * 12 + (month - 1) + amount
        let targetYear = absoluteMonth / 12
        let targetMonth = absoluteMonth % 12 + 1

        var firstComponents = DateComponents()
        firstComponents.calendar = calendar
        firstComponents.timeZone = calendar.timeZone
        firstComponents.year = targetYear
        firstComponents.month = targetMonth
        firstComponents.day = 1

        guard let firstOfMonth = calendar.date(from: firstComponents),
              let validDays = calendar.range(of: .day, in: .month, for: firstOfMonth) else {
            return nil
        }

        var targetComponents = firstComponents
        targetComponents.day = min(day, validDays.count)
        return calendar.date(from: targetComponents).map { calendar.startOfDay(for: $0) }
    }
}
