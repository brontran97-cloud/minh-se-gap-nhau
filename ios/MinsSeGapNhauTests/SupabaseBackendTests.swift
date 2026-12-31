import XCTest
@testable import MinsSeGapNhau

final class SupabaseBackendTests: XCTestCase {
    func testEmailNormalizationTrimsWhitespaceAndLowercases() {
        XCTAssertEqual(
            BackendInputValidator.normalizedEmail("  PERSON@Example.com  "),
            "person@example.com"
        )
    }

    func testEmailRequiresLocalAndDomainParts() {
        XCTAssertNil(BackendInputValidator.normalizedEmail("@example.com"))
        XCTAssertNil(BackendInputValidator.normalizedEmail("person@"))
        XCTAssertNil(BackendInputValidator.normalizedEmail("person@example"))
    }

    func testEmailRejectsWhitespaceAndMultipleSeparators() {
        XCTAssertNil(BackendInputValidator.normalizedEmail("person @example.com"))
        XCTAssertNil(BackendInputValidator.normalizedEmail("person@@example.com"))
    }

    func testEmailRejectsValuesLongerThanMaximumLength() {
        let localPart = String(repeating: "a", count: 245)
        XCTAssertNil(BackendInputValidator.normalizedEmail("\(localPart)@example.com"))
    }

    func testSixDigitASCIIEmailCodeIsAccepted() {
        XCTAssertTrue(BackendInputValidator.isValidEmailCode("123456"))
        XCTAssertTrue(BackendInputValidator.isValidEmailCode(" 123456 "))
    }

    func testEmailCodeRejectsIncorrectLength() {
        XCTAssertFalse(BackendInputValidator.isValidEmailCode("12345"))
        XCTAssertFalse(BackendInputValidator.isValidEmailCode("1234567"))
        XCTAssertFalse(BackendInputValidator.isValidEmailCode(""))
    }

    func testEmailCodeRejectsNonNumericAndNonASCIIDigits() {
        XCTAssertFalse(BackendInputValidator.isValidEmailCode("12A456"))
        XCTAssertFalse(BackendInputValidator.isValidEmailCode("１２３４５６"))
    }
}
