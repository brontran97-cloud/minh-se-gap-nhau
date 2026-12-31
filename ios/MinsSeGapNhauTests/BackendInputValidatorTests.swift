import XCTest
@testable import MinsSeGapNhau

final class BackendInputValidatorTests: XCTestCase {
    func testEmailIsTrimmedAndNormalizedToLowercase() {
        XCTAssertEqual(
            BackendInputValidator.normalizedEmail("  HELLO@example.com  "),
            "hello@example.com"
        )
    }

    func testEmailWithoutDomainSuffixIsRejected() {
        XCTAssertNil(BackendInputValidator.normalizedEmail("hello@example"))
    }

    func testEmailWithWhitespaceIsRejected() {
        XCTAssertNil(BackendInputValidator.normalizedEmail("hello @example.com"))
    }

    func testEmailWithMultipleSeparatorsIsRejected() {
        XCTAssertNil(BackendInputValidator.normalizedEmail("hello@@example.com"))
    }

    func testSixDigitEmailCodeIsAccepted() {
        XCTAssertTrue(BackendInputValidator.isValidEmailCode(" 123456 "))
    }

    func testShortOrLongEmailCodeIsRejected() {
        XCTAssertFalse(BackendInputValidator.isValidEmailCode("12345"))
        XCTAssertFalse(BackendInputValidator.isValidEmailCode("1234567"))
    }

    func testNonNumericEmailCodeIsRejected() {
        XCTAssertFalse(BackendInputValidator.isValidEmailCode("12A456"))
    }

    func testNonAsciiDigitsAreRejected() {
        XCTAssertFalse(BackendInputValidator.isValidEmailCode("１２３４５６"))
    }
}
