import XCTest
@testable import MinsSeGapNhau

final class RelationshipDateCalculatorTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return value
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func testElapsedCalendarDurationAcrossYears() {
        let result = RelationshipDateCalculator.overview(
            startDateISO: "2024-09-14",
            now: date(2026, 12, 31),
            calendar: calendar
        )

        XCTAssertEqual(result?.totalDays, 838)
        XCTAssertEqual(result?.years, 2)
        XCTAssertEqual(result?.months, 3)
        XCTAssertEqual(result?.days, 17)
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day], from: result!.nextMonthlyAnniversary),
            DateComponents(year: 2027, month: 1, day: 14)
        )
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day], from: result!.nextYearlyAnniversary),
            DateComponents(year: 2027, month: 9, day: 14)
        )
    }

    func testThirtyFirstClampsToEndOfShortMonth() {
        let result = RelationshipDateCalculator.overview(
            startDateISO: "2025-01-31",
            now: date(2025, 2, 28),
            calendar: calendar
        )

        XCTAssertEqual(result?.completedMonths, 1)
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day], from: result!.nextMonthlyAnniversary),
            DateComponents(year: 2025, month: 3, day: 31)
        )
    }

    func testLeapDayAnniversaryUsesFebruaryTwentyEightInNonLeapYear() {
        let result = RelationshipDateCalculator.overview(
            startDateISO: "2024-02-29",
            now: date(2025, 2, 28),
            calendar: calendar
        )

        XCTAssertEqual(result?.years, 1)
        XCTAssertEqual(result?.months, 0)
        XCTAssertEqual(result?.days, 0)
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day], from: result!.nextYearlyAnniversary),
            DateComponents(year: 2026, month: 2, day: 28)
        )
    }

    func testInvalidAndFutureStartDatesAreRejected() {
        XCTAssertNil(
            RelationshipDateCalculator.overview(
                startDateISO: "2025-02-30",
                now: date(2025, 4, 1),
                calendar: calendar
            )
        )
        XCTAssertNil(
            RelationshipDateCalculator.overview(
                startDateISO: "2027-01-01",
                now: date(2026, 12, 31),
                calendar: calendar
            )
        )
    }
}
