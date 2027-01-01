import Combine
import CoreLocation
import Foundation

@MainActor
final class OneShotLocationProvider: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published var placeLabel = ""
    @Published var errorMessage: String?
    @Published private(set) var isLoading = false

    private let locationManager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var requestIsActive = false

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.allowsBackgroundLocationUpdates = false
    }

    func requestCurrentPlace() {
        guard CLLocationManager.locationServicesEnabled() else {
            errorMessage = "Dịch vụ vị trí đang tắt trên iPhone."
            return
        }

        errorMessage = nil
        placeLabel = ""

        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            requestSingleLocation()
        case .denied, .restricted:
            errorMessage = "Quyền vị trí đang bị tắt. Bạn có thể nhập địa điểm thủ công."
        @unknown default:
            errorMessage = "Không xác định được trạng thái quyền vị trí."
        }
    }

    func clear() {
        placeLabel = ""
        errorMessage = nil
        isLoading = false
        requestIsActive = false
        geocoder.cancelGeocode()
        locationManager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            requestSingleLocation()
        case .denied, .restricted:
            isLoading = false
            errorMessage = "Bạn chưa cấp quyền vị trí. Có thể nhập địa điểm thủ công."
        case .notDetermined:
            break
        @unknown default:
            isLoading = false
            errorMessage = "Không xác định được trạng thái quyền vị trí."
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard requestIsActive else { return }
        requestIsActive = false

        guard let latestLocation = locations.last else {
            isLoading = false
            errorMessage = "Không nhận được vị trí. Vui lòng thử lại hoặc nhập địa điểm."
            return
        }

        geocoder.reverseGeocodeLocation(latestLocation) { [weak self] placemarks, error in
            Task { @MainActor in
                guard let self else { return }
                self.isLoading = false

                if let error {
                    self.errorMessage = error.localizedDescription
                    return
                }

                guard let placemark = placemarks?.first else {
                    self.errorMessage = "Không xác định được tên địa điểm. Bạn có thể nhập thủ công."
                    return
                }

                let pieces = [
                    placemark.locality,
                    placemark.administrativeArea,
                    placemark.country
                ]
                .compactMap { value -> String? in
                    guard let value, !value.isEmpty else { return nil }
                    return value
                }

                self.placeLabel = pieces.joined(separator: " · ")
                if self.placeLabel.isEmpty {
                    self.errorMessage = "Không xác định được tên địa điểm. Bạn có thể nhập thủ công."
                }
            }
        }

        // This feature intentionally requests one fix only; it never starts background tracking.
        manager.stopUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard requestIsActive else { return }
        requestIsActive = false
        isLoading = false
        errorMessage = error.localizedDescription
    }

    private func requestSingleLocation() {
        guard !isLoading else { return }
        errorMessage = nil
        requestIsActive = true
        isLoading = true
        locationManager.requestLocation()
    }
}
