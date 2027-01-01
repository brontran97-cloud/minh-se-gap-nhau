import XCTest
@testable import MinsSeGapNhau

final class RelationshipDateCalculatorTests: XCTestCase {
    private func gregorianCalendar(_ timeZoneID: String = "Asia/Ho_Chi_Minh") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneID)!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func assertDate(
        _ actual: Date,
        year: Int,
        month: Int,
        day: Int,
        calendar: Calendar,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let components = calendar.dateComponents([.year, .month, .day], from: actual)
        XCTAssertEqual(components.year, year, file: file, line: line)
        XCTAssertEqual(components.month, month, file: file, line: line)
        XCTAssertEqual(components.day, day, file: file, line: line)
    }

    func testElapsedCalendarDurationAcrossYears() {
        let calendar = gregorianCalendar()
        let result = RelationshipDateCalculator.overview(
            startDateISO: "2024-09-14",
            now: date(2026, 12, 31, calendar: calendar),
            calendar: calendar
        )

        XCTAssertEqual(result?.totalDays, 838)
        XCTAssertEqual(result?.years, 2)
        XCTAssertEqual(result?.months, 3)
        XCTAssertEqual(result?.days, 17)
        if let result {
            assertDate(result.nextMonthlyAnniversary, year: 2027, month: 1, day: 14, calendar: calendar)
            assertDate(result.nextYearlyAnniversary, year: 2027, month: 9, day: 14, calendar: calendar)
        } else {
            XCTFail("Expected a relationship duration")
        }
    }

    func testThirtyFirstClampsToEndOfShortMonth() {
        let calendar = gregorianCalendar()
        let result = RelationshipDateCalculator.overview(
            startDateISO: "2025-01-31",
            now: date(2025, 2, 28, calendar: calendar),
            calendar: calendar
        )

        XCTAssertEqual(result?.completedMonths, 1)
        if let result {
            assertDate(result.nextMonthlyAnniversary, year: 2025, month: 3, day: 31, calendar: calendar)
        } else {
            XCTFail("Expected a relationship duration")
        }
    }

    func testLeapDayAnniversaryUsesFebruaryTwentyEightInNonLeapYear() {
        let calendar = gregorianCalendar()
        let result = RelationshipDateCalculator.overview(
            startDateISO: "2024-02-29",
            now: date(2025, 2, 28, calendar: calendar),
            calendar: calendar
        )

        XCTAssertEqual(result?.years, 1)
        XCTAssertEqual(result?.months, 0)
        XCTAssertEqual(result?.days, 0)
        if let result {
            assertDate(result.nextYearlyAnniversary, year: 2026, month: 2, day: 28, calendar: calendar)
        } else {
            XCTFail("Expected a relationship duration")
        }
    }

    func testElapsedDaysAreCalendarDaysAcrossDaylightSavingTransition() {
        let calendar = gregorianCalendar("America/New_York")
        let result = RelationshipDateCalculator.overview(
            startDateISO: "2025-03-08",
            now: date(2025, 3, 10, calendar: calendar),
            calendar: calendar
        )

        XCTAssertEqual(result?.totalDays, 2)
        XCTAssertEqual(result?.days, 2)
    }

    func testInvalidAndFutureStartDatesAreRejected() {
        let calendar = gregorianCalendar()
        XCTAssertNil(
            RelationshipDateCalculator.overview(
                startDateISO: "2025-02-30",
                now: date(2025, 4, 1, calendar: calendar),
                calendar: calendar
            )
        )
        XCTAssertNil(
            RelationshipDateCalculator.overview(
                startDateISO: "2027-01-01",
                now: date(2026, 12, 31, calendar: calendar),
                calendar: calendar
            )
        )
    }
}
