import XCTest
@testable import MinsSeGapNhau

final class ProfileLocationMetricsTests: XCTestCase {
    private func location(_ city: String, _ latitude: Double, _ longitude: Double, _ zone: String) -> ProfileLocation {
        ProfileLocation(city: city, region: nil, country: "Test", countryCode: "US",
                        latitude: latitude, longitude: longitude, timeZoneID: zone, updatedAt: nil)
    }
    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    func testSameCoordinatesProduceZeroDistance() {
        let a = location("A", 10.12, 106.21, "Asia/Ho_Chi_Minh")
        let b = location("B", 10.12, 106.21, "Asia/Ho_Chi_Minh")
        XCTAssertEqual(ProfileLocationMetrics.distanceKilometers(from: a, to: b), 0, accuracy: 0.001)
    }

    func testParisToLondonIsApproximateGreatCircleDistance() {
        let a = location("Paris", 48.86, 2.35, "Europe/Paris")
        let b = location("London", 51.51, -0.13, "Europe/London")
        XCTAssertEqual(ProfileLocationMetrics.distanceKilometers(from: a, to: b), 343, accuracy: 5)
    }

    func testSameTimezoneIsIdentified() {
        XCTAssertEqual(ProfileLocationMetrics.timeDifferenceDescription(
            localTimeZoneID: "Asia/Ho_Chi_Minh",
            partnerTimeZoneID: "Asia/Ho_Chi_Minh",
            at: date("2027-01-01T12:00:00Z")
        ), "Hai bạn cùng múi giờ.")
    }

    func testLondonDaylightSavingChangesCurrentTimeDifference() {
        let winter = ProfileLocationMetrics.timeDifferenceDescription(
            localTimeZoneID: "Asia/Ho_Chi_Minh", partnerTimeZoneID: "Europe/London",
            at: date("2027-01-01T12:00:00Z")
        )
        let summer = ProfileLocationMetrics.timeDifferenceDescription(
            localTimeZoneID: "Asia/Ho_Chi_Minh", partnerTimeZoneID: "Europe/London",
            at: date("2027-07-01T12:00:00Z")
        )
        XCTAssertEqual(winter, "Giờ của người ấy chậm hơn bạn 7 giờ.")
        XCTAssertEqual(summer, "Giờ của người ấy chậm hơn bạn 6 giờ.")
    }

    func testDifferentZonesCanHaveTheSameCurrentOffset() {
        XCTAssertEqual(ProfileLocationMetrics.timeDifferenceDescription(
            localTimeZoneID: "Africa/Abidjan", partnerTimeZoneID: "Europe/London",
            at: date("2027-01-01T12:00:00Z")
        ), "Hiện tại hai bạn đang cùng giờ địa phương.")
    }
}