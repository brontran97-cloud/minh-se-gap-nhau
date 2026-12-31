import Foundation

struct CloudflareConfiguration {
    let apiURL: URL

    static func load(from bundle: Bundle = .main) -> CloudflareConfiguration? {
        guard let value = bundle.object(forInfoDictionaryKey: "CLOUDFLARE_API_URL") as? String else {
            return nil
        }
        return make(apiURLString: value)
    }

    static func make(apiURLString: String) -> CloudflareConfiguration? {
        let normalized = apiURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty,
              !normalized.contains("$("),
              let url = URL(string: normalized),
              let host = url.host,
              !host.isEmpty,
              url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host))
        else { return nil }
        return CloudflareConfiguration(apiURL: url)
    }
}
