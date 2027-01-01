import Foundation

struct SupabaseConfiguration {
    let projectURL: URL
    let publishableKey: String

    static func load(from bundle: Bundle = .main) -> SupabaseConfiguration? {
        guard
            let urlValue = bundle.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
            let keyValue = bundle.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String
        else {
            return nil
        }

        return make(
            projectURLString: urlValue,
            publishableKey: keyValue
        )
    }

    static func make(
        projectURLString: String,
        publishableKey: String
    ) -> SupabaseConfiguration? {
        let normalizedURL = projectURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedKey = publishableKey.trimmingCharacters(in: .whitespacesAndNewlines)

        guard
            !normalizedURL.isEmpty,
            !normalizedURL.contains("$("),
            !normalizedKey.isEmpty,
            !normalizedKey.contains("$("),
            normalizedKey != "sb_publishable_REPLACE_ME",
            let projectURL = URL(string: normalizedURL),
            let host = projectURL.host,
            !host.isEmpty
        else {
            return nil
        }

        let isSecure = projectURL.scheme == "https"
        let isLocalDevelopment = projectURL.scheme == "http"
            && ["localhost", "127.0.0.1", "::1"].contains(host)

        guard isSecure || isLocalDevelopment else {
            return nil
        }

        return SupabaseConfiguration(
            projectURL: projectURL,
            publishableKey: normalizedKey
        )
    }
}
