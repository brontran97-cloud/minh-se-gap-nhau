import XCTest
@testable import MinsSeGapNhau

final class AppLinkRouterTests: XCTestCase {
    private let validToken = String(repeating: "A", count: 43)

    func testValidInvitationLinkStoresPendingToken() async {
        await MainActor.run {
            let router = AppLinkRouter()
            let url = URL(string: "minhsegapnhau://pair?token=\(validToken)")!

            router.handle(url)

            XCTAssertEqual(router.pendingInvitationToken, validToken)
        }
    }

    func testUnrelatedSchemeAndHostAreRejected() async {
        await MainActor.run {
            let router = AppLinkRouter()

            router.handle(URL(string: "https://pair?token=\(validToken)")!)
            XCTAssertNil(router.pendingInvitationToken)

            router.handle(URL(string: "minhsegapnhau://auth-callback?token=\(validToken)")!)
            XCTAssertNil(router.pendingInvitationToken)
        }
    }

    func testMalformedTokenIsRejected() async {
        await MainActor.run {
            let router = AppLinkRouter()

            router.handle(URL(string: "minhsegapnhau://pair?token=invalid")!)

            XCTAssertNil(router.pendingInvitationToken)
        }
    }

    func testDuplicateOrUnexpectedQueryParametersAreRejected() async {
        await MainActor.run {
            let router = AppLinkRouter()

            router.handle(
                URL(string: "minhsegapnhau://pair?token=\(validToken)&token=\(validToken)")!
            )
            XCTAssertNil(router.pendingInvitationToken)

            router.handle(
                URL(string: "minhsegapnhau://pair?token=\(validToken)&redirect=other")!
            )
            XCTAssertNil(router.pendingInvitationToken)
        }
    }

    func testUnexpectedPathOrFragmentIsRejected() async {
        await MainActor.run {
            let router = AppLinkRouter()

            router.handle(URL(string: "minhsegapnhau://pair/extra?token=\(validToken)")!)
            XCTAssertNil(router.pendingInvitationToken)

            router.handle(URL(string: "minhsegapnhau://pair?token=\(validToken)#unexpected")!)
            XCTAssertNil(router.pendingInvitationToken)
        }
    }

    func testPendingTokenCanBeClearedAfterPairing() async {
        await MainActor.run {
            let router = AppLinkRouter()
            router.handle(URL(string: "minhsegapnhau://pair?token=\(validToken)")!)

            router.clearPendingInvitation()

            XCTAssertNil(router.pendingInvitationToken)
        }
    }
}
