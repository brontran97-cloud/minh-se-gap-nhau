import Foundation
import Supabase

enum SupabaseClientProvider {
    static let shared: SupabaseClient? = makeClient(
        urlString: Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
        publishableKey: Bundle.main.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String
    )

    static var isConfigured: Bool {
        shared != nil
    }

    static func makeClient(urlString: String?, publishableKey: String?) -> SupabaseClient? {
        guard
            let urlString,
            let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
            url.scheme == "https",
            url.host?.isEmpty == false,
            !urlString.contains("$("),
            let publishableKey,
            !publishableKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !publishableKey.contains("$(")
        else {
            return nil
        }

        return SupabaseClient(supabaseURL: url, supabaseKey: publishableKey)
    }
}
