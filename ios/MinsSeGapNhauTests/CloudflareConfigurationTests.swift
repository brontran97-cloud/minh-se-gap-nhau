import XCTest
@testable import MinsSeGapNhau

final class CloudflareConfigurationTests: XCTestCase {
    func testValidHTTPSAPIURLIsAccepted() {
        let configuration = CloudflareConfiguration.make(apiURLString: "https://minh-se-gap-nhau-api.example.workers.dev")
        XCTAssertEqual(configuration?.apiURL.absoluteString, "https://minh-se-gap-nhau-api.example.workers.dev")
    }

    func testConfigurationTrimsWhitespace() {
        let configuration = CloudflareConfiguration.make(apiURLString: "  https://api.example.workers.dev  ")
        XCTAssertEqual(configuration?.apiURL.host, "api.example.workers.dev")
    }

    func testLocalHTTPDevelopmentURLIsAccepted() {
        let configuration = CloudflareConfiguration.make(apiURLString: "http://127.0.0.1:8787")
        XCTAssertEqual(configuration?.apiURL.host, "127.0.0.1")
    }

    func testRemoteHTTPURLIsRejected() {
        XCTAssertNil(CloudflareConfiguration.make(apiURLString: "http://api.example.workers.dev"))
    }

    func testMissingAndUnresolvedValuesAreRejected() {
        XCTAssertNil(CloudflareConfiguration.make(apiURLString: ""))
        XCTAssertNil(CloudflareConfiguration.make(apiURLString: "$(CLOUDFLARE_API_URL)"))
    }
}
