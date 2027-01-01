import MapKit
import SwiftUI

private struct LocationSearchResult: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let location: ProfileLocation
}

struct ProfileLocationEditor: View {
    @Environment(\.dismiss) private var dismiss
    let initialLocation: ProfileLocation?
    let onSave: (ProfileLocation) -> Void
    @State private var query = ""
    @State private var results: [LocationSearchResult] = []
    @State private var isSearching = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Chọn thành phố hoặc khu vực")
                        .font(AppTypography.sectionTitle).foregroundStyle(AppTheme.charcoal)
                    Text("Tìm nơi bạn đang sống hoặc đang ở hiện tại. Bạn có thể cập nhật lại bất cứ lúc nào.")
                        .font(AppTypography.secondary).foregroundStyle(AppTheme.muted)
                    HStack(spacing: 10) {
                        TextField("Ví dụ: Hà Nội, Việt Nam", text: $query)
                            .textInputAutocapitalization(.words).autocorrectionDisabled()
                            .padding(14)
                            .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.border, lineWidth: 1))
                        Button { Task { await searchPlaces() } } label: {
                            if isSearching { ProgressView().tint(.white) } else { Image(systemName: "magnifyingglass") }
                        }
                        .frame(width: 48, height: 48).foregroundStyle(.white).background(AppTheme.burgundy, in: Circle())
                        .disabled(isSearching || query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                    }
                    if let errorMessage { Text(errorMessage).font(AppTypography.caption).foregroundStyle(.red) }
                    ForEach(results) { result in
                        Button {
                            onSave(result.location)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "mappin.and.ellipse").foregroundStyle(AppTheme.burgundy)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.title).font(AppTypography.secondary.weight(.semibold)).foregroundStyle(AppTheme.charcoal)
                                    Text(result.subtitle).font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                                    Text(result.location.timeZoneID).font(AppTypography.caption).foregroundStyle(AppTheme.dustyRose)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(AppTheme.muted)
                            }
                            .padding(12).background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 15))
                        }
                        .buttonStyle(.plain)
                    }
                    if results.isEmpty && !isSearching {
                        Text("Tìm tên thành phố và quốc gia, sau đó chọn kết quả có múi giờ phù hợp.")
                            .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Quyền riêng tư vị trí", systemImage: "lock.shield")
                            .font(AppTypography.secondary.weight(.semibold)).foregroundStyle(AppTheme.charcoal)
                        Text("Chỉ lưu thành phố/khu vực, quốc gia và tọa độ đã làm tròn để ước tính khoảng cách. Không lưu địa chỉ nhà, không theo dõi vị trí nền và không lưu lịch sử di chuyển. Chỉ người đang ghép đôi cùng bạn mới xem được.")
                            .font(AppTypography.caption).foregroundStyle(AppTheme.muted)
                    }
                    .padding(15).background(AppTheme.dustyRose.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                }
                .padding(22)
            }
            .background(AppTheme.ivory.ignoresSafeArea())
            .navigationTitle("Cập nhật vị trí").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Đóng") { dismiss() }.tint(AppTheme.burgundy) } }
        }
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        .onAppear {
            if let initialLocation, query.isEmpty { query = "\(initialLocation.city), \(initialLocation.country)" }
        }
    }

    @MainActor
    private func searchPlaces() async {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 2 else { return }
        isSearching = true
        errorMessage = nil
        results = []
        defer { isSearching = false }
        do {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = value
            request.resultTypes = [.address]
            let response = try await MKLocalSearch(request: request).start()
            for item in response.mapItems.prefix(8) {
                let place = item.placemark
                let city = (place.locality ?? place.subAdministrativeArea ?? item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let country = (place.country ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let code = (place.isoCountryCode ?? "").uppercased()
                let coordinate = place.coordinate
                guard !city.isEmpty, !country.isEmpty, code.count == 2,
                      let zone = item.timeZone?.identifier,
                      coordinate.latitude.isFinite, coordinate.longitude.isFinite else { continue }
                let region = place.administrativeArea?.trimmingCharacters(in: .whitespacesAndNewlines)
                let location = ProfileLocation(
                    city: city, region: region?.isEmpty == true ? nil : region,
                    country: country, countryCode: code,
                    latitude: (coordinate.latitude * 100).rounded() / 100,
                    longitude: (coordinate.longitude * 100).rounded() / 100,
                    timeZoneID: zone, updatedAt: nil
                )
                results.append(LocationSearchResult(
                    title: city,
                    subtitle: [region, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "),
                    location: location
                ))
            }
            if results.isEmpty {
                errorMessage = "Không tìm được thành phố có thông tin múi giờ. Hãy nhập tên thành phố kèm quốc gia."
            }
        } catch {
            errorMessage = "Không thể tìm địa điểm lúc này. Hãy kiểm tra kết nối mạng và thử lại."
        }
    }
}
