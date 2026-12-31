import XCTest
@testable import MinsSeGapNhau

final class SupabaseClientProviderTests: XCTestCase {
    func testClientIsUnavailableWhenConfigurationIsMissing() {
        XCTAssertNil(
            SupabaseClientProvider.makeClient(
                urlString: nil,
                publishableKey: nil
            )
        )
    }

    func testClientRejectsNonHTTPSProjectURL() {
        XCTAssertNil(
            SupabaseClientProvider.makeClient(
                urlString: "http://project.example",
                publishableKey: "sb_publishable_test"
            )
        )
    }

    func testClientRejectsUnresolvedBuildSettings() {
        XCTAssertNil(
            SupabaseClientProvider.makeClient(
                urlString: "$(SUPABASE_URL)",
                publishableKey: "$(SUPABASE_PUBLISHABLE_KEY)"
            )
        )
    }
}
