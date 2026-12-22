import Foundation

/// App configuration — environment-aware settings.
enum Configuration {
    /// API base URL (RN `EXPO_PUBLIC_API_BASE_URL`).
    /// Order: `API_BASE_URL` scheme env var (Debug only) → `APIBaseURL` in Info.plist → production.
    static var apiBaseURL: String {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["API_BASE_URL"]?.nilIfBlank { return override }
        #endif
        return (Bundle.main.infoDictionary?["APIBaseURL"] as? String)?.nilIfBlank ?? "https://linxwell.app"
    }

    /// Unit tests launch the whole app. It must stay idle then, or it would call the live server.
    static var isRunningTests: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    /// Clerk publishable key. Set in Xcode build settings or Info.plist.
    static var clerkPublishableKey: String {
        Bundle.main.infoDictionary?["ClerkPublishableKey"] as? String ?? ""
    }

    /// Supabase URL (only used for support tickets + staff permissions).
    static var supabaseURL: String {
        Bundle.main.infoDictionary?["SupabaseURL"] as? String ?? ""
    }

    /// Public Tap web app (customer landing pages). Mirrors RN `EXPO_PUBLIC_TAP_WEB_URL`.
    static var tapWebURL: String {
        (Bundle.main.infoDictionary?["TapWebURL"] as? String)?.nilIfBlank ?? "https://linxwell-tap.app"
    }

    /// Apple Pay merchant ID (e.g. `merchant.com.linxwell.tap`) for the shop's PaymentSheet.
    /// Apple Pay is offered only when this is set and the app has the matching
    /// In-App Payments entitlement; cards work without it.
    static var applePayMerchantID: String? {
        (Bundle.main.infoDictionary?["ApplePayMerchantID"] as? String)?.nilIfBlank
    }

    /// Supabase anon key.
    static var supabaseAnonKey: String {
        Bundle.main.infoDictionary?["SupabaseAnonKey"] as? String ?? ""
    }
}
