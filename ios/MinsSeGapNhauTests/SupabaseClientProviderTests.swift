import XCTest
@testable import MinsSeGapNhau

final class SupabaseConfigurationTests: XCTestCase {
    func testValidHTTPSConfigurationIsAccepted() {
        let configuration = SupabaseConfiguration.make(
            projectURLString: "https://project-ref.supabase.co",
            publishableKey: "sb_publishable_test"
        )

        XCTAssertEqual(configuration?.projectURL.absoluteString, "https://project-ref.supabase.co")
        XCTAssertEqual(configuration?.publishableKey, "sb_publishable_test")
    }

    func testConfigurationTrimsSurroundingWhitespace() {
        let configuration = SupabaseConfiguration.make(
            projectURLString: "  https://project-ref.supabase.co  ",
            publishableKey: "  sb_publishable_test  "
        )

        XCTAssertEqual(configuration?.projectURL.host, "project-ref.supabase.co")
        XCTAssertEqual(configuration?.publishableKey, "sb_publishable_test")
    }

    func testLocalHTTPDevelopmentURLIsAccepted() {
        let configuration = SupabaseConfiguration.make(
            projectURLString: "http://127.0.0.1:54321",
            publishableKey: "local-development-key"
        )

        XCTAssertEqual(configuration?.projectURL.host, "127.0.0.1")
    }

    func testRemoteHTTPConfigurationIsRejected() {
        XCTAssertNil(
            SupabaseConfiguration.make(
                projectURLString: "http://project-ref.supabase.co",
                publishableKey: "sb_publishable_test"
            )
        )
    }

    func testUnresolvedBuildSettingsAreRejected() {
        XCTAssertNil(
            SupabaseConfiguration.make(
                projectURLString: "$(SUPABASE_URL)",
                publishableKey: "$(SUPABASE_PUBLISHABLE_KEY)"
            )
        )
    }

    func testPlaceholderPublishableKeyIsRejected() {
        XCTAssertNil(
            SupabaseConfiguration.make(
                projectURLString: "https://project-ref.supabase.co",
                publishableKey: "sb_publishable_REPLACE_ME"
            )
        )
    }

    func testMissingURLOrKeyIsRejected() {
        XCTAssertNil(
            SupabaseConfiguration.make(
                projectURLString: "",
                publishableKey: "sb_publishable_test"
            )
        )
        XCTAssertNil(
            SupabaseConfiguration.make(
                projectURLString: "https://project-ref.supabase.co",
                publishableKey: " "
            )
        )
    }
}
