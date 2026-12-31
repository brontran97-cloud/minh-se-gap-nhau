import XCTest
@testable import MinsSeGapNhau

final class SharedSpaceDateCodecTests: XCTestCase {
    func testTimestampRoundTripsWithFractionalSeconds() {
        let source = Date(timeIntervalSince1970: 1_798_765_432.125)
        let encoded = SharedSpaceDateCodec.timestampString(from: source)
        let decoded = SharedSpaceDateCodec.parseTimestamp(encoded)

        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.timeIntervalSince1970 ?? 0, source.timeIntervalSince1970, accuracy: 0.001)
    }

    func testTimestampAcceptsServerValueWithoutFractionalSeconds() {
        XCTAssertNotNil(SharedSpaceDateCodec.parseTimestamp("2026-12-31T12:30:00Z"))
    }

    func testDateOnlyValidationRejectsImpossibleDates() {
        XCTAssertTrue(SharedSpaceDateCodec.isValidDateOnly("2024-02-29"))
        XCTAssertFalse(SharedSpaceDateCodec.isValidDateOnly("2025-02-29"))
        XCTAssertFalse(SharedSpaceDateCodec.isValidDateOnly("2026-13-01"))
        XCTAssertFalse(SharedSpaceDateCodec.isValidDateOnly("2026-1-01"))
    }

    func testLocalTimestampUsesTheProvidedTimezone() {
        let date = Date(timeIntervalSince1970: 1_798_765_432)
        let timezone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let localValue = SharedSpaceDateCodec.localTimestampString(from: date, timeZone: timezone)

        XCTAssertEqual(localValue.count, 19)
        XCTAssertTrue(localValue.contains("T"))
    }
}
