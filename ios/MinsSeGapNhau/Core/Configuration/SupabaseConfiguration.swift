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

        let urlString = urlValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let publishableKey = keyValue.trimmingCharacters(in: .whitespacesAndNewlines)

        guard
            let projectURL = URL(string: urlString),
            let host = projectURL.host,
            !publishableKey.isEmpty,
            publishableKey != "sb_publishable_REPLACE_ME"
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
            publishableKey: publishableKey
        )
    }
}
