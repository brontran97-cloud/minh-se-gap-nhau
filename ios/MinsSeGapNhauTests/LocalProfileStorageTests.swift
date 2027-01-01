import XCTest
import UIKit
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
    func testDisplayNameCacheKeyIsIsolatedPerAccount() {
        let firstUser = UUID()
        let secondUser = UUID()

        XCTAssertNotEqual(
            LocalProfileStorage.displayNameKey(for: firstUser),
            LocalProfileStorage.displayNameKey(for: secondUser)
        )
        XCTAssertEqual(LocalProfileStorage.displayNameKey(for: nil), LocalProfileStorage.displayNameKey)
    }

    func testAvatarCanBeSavedAndLoaded() throws {
        let image = UIImage(systemName: "heart.fill")!
        try LocalProfileStorage.saveAvatar(image)

        defer {
            try? LocalProfileStorage.removeAvatar()
        }

        XCTAssertNotNil(LocalProfileStorage.loadAvatar())
    }

    func testRemovingMissingAvatarDoesNotThrow() throws {
        try LocalProfileStorage.removeAvatar()
        XCTAssertNil(LocalProfileStorage.loadAvatar())
    }

}
