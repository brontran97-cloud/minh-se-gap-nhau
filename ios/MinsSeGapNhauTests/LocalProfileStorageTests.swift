import XCTest
@testable import MinsSeGapNhau

final class LocalProfileStorageTests: XCTestCase {
    func testDisplayNameTrimsSurroundingWhitespace() {
        XCTAssertEqual(
            LocalProfileStorage.normalizedDisplayName("  Minh Anh  "),
            "Minh Anh"
        )
    }

    func testEmptyDisplayNameIsRejected() {
        XCTAssertNil(LocalProfileStorage.normalizedDisplayName("   \n  "))
    }

    func testDisplayNameIsLimitedToFortyCharacters() {
        let input = String(repeating: "A", count: 45)
        let result = LocalProfileStorage.normalizedDisplayName(input)

        XCTAssertEqual(result?.count, 40)
    }
}
