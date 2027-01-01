import Foundation

enum ProfileLocationMetrics {
    private static let earthRadiusKilometers = 6_371.0088

    static func distanceKilometers(from first: ProfileLocation, to second: ProfileLocation) -> Double {
        let latitude1 = first.latitude * .pi / 180
        let latitude2 = second.latitude * .pi / 180
        let deltaLatitude = (second.latitude - first.latitude) * .pi / 180
        let deltaLongitude = (second.longitude - first.longitude) * .pi / 180
        let raw = pow(sin(deltaLatitude / 2), 2)
            + cos(latitude1) * cos(latitude2) * pow(sin(deltaLongitude / 2), 2)
        let haversine = min(1, max(0, raw))
        return earthRadiusKilometers * 2 * atan2(sqrt(haversine), sqrt(1 - haversine))
    }

    static func formattedDistance(_ value: Double) -> String {
        value < 100 ? String(format: "%.1f", value) : String(format: "%.0f", value)
    }

    static func localTime(for timeZoneID: String, at date: Date) -> String? {
        guard let zone = TimeZone(identifier: timeZoneID) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = zone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func utcOffset(for timeZoneID: String, at date: Date) -> String {
        guard let zone = TimeZone(identifier: timeZoneID) else { return timeZoneID }
        let seconds = zone.secondsFromGMT(for: date)
        let sign = seconds >= 0 ? "+" : "-"
        let absolute = abs(seconds)
        return String(format: "UTC%@%02d:%02d", sign, absolute / 3600, (absolute % 3600) / 60)
    }

    static func timeDifferenceDescription(localTimeZoneID: String, partnerTimeZoneID: String, at date: Date) -> String? {
        guard let local = TimeZone(identifier: localTimeZoneID),
              let partner = TimeZone(identifier: partnerTimeZoneID) else { return nil }
        if localTimeZoneID == partnerTimeZoneID { return "Hai bạn cùng múi giờ." }
        let difference = partner.secondsFromGMT(for: date) - local.secondsFromGMT(for: date)
        if difference == 0 { return "Hiện tại hai bạn đang cùng giờ địa phương." }
        let total = abs(difference) / 60
        let hours = total / 60
        let minutes = total % 60
        let amount = hours > 0 && minutes > 0 ? "\(hours) giờ \(minutes) phút" : hours > 0 ? "\(hours) giờ" : "\(minutes) phút"
        return difference > 0 ? "Giờ của người ấy nhanh hơn bạn \(amount)." : "Giờ của người ấy chậm hơn bạn \(amount)."
    }
}
