import XCTest
@testable import MinsSeGapNhau

final class PairingTokenCodecTests: XCTestCase {
    func testGeneratedTokenUsesURLSafeBase64WithoutPadding() throws {
        let token = try PairingTokenCodec.generate()

        XCTAssertEqual(token.count, 43)
        XCTAssertTrue(token.unicodeScalars.allSatisfy { scalar in
            (48...57).contains(scalar.value)
                || (65...90).contains(scalar.value)
                || (97...122).contains(scalar.value)
                || scalar.value == 45
                || scalar.value == 95
        })
    }

    func testGeneratedTokenPassesDeepLinkValidation() throws {
        XCTAssertTrue(PairingTokenCodec.isValid(try PairingTokenCodec.generate()))
        XCTAssertFalse(PairingTokenCodec.isValid("bad-token"))
    }

    func testGeneratedTokensAreUnique() throws {
        let firstToken = try PairingTokenCodec.generate()
        let secondToken = try PairingTokenCodec.generate()

        XCTAssertNotEqual(firstToken, secondToken)
    }

    func testTokenHashIsStableAndUsesSha256HexEncoding() throws {
        let token = try PairingTokenCodec.generate()
        let firstHash = try PairingTokenCodec.sha256Hash(for: token)
        let secondHash = try PairingTokenCodec.sha256Hash(for: token)

        XCTAssertEqual(firstHash, secondHash)
        XCTAssertEqual(firstHash.count, 64)
        XCTAssertTrue(firstHash.allSatisfy(\.isHexDigit))
    }

    func testMalformedTokensAreRejected() {
        XCTAssertThrowsError(try PairingTokenCodec.sha256Hash(for: "not-a-token"))
        XCTAssertThrowsError(try PairingTokenCodec.sha256Hash(for: String(repeating: "!", count: 43)))
        XCTAssertThrowsError(try PairingTokenCodec.sha256Hash(for: ""))
    }
}
