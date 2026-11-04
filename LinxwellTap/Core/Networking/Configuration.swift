import Foundation

/// App configuration — environment-aware settings.
enum Configuration {
    /// API base URL. Set via build scheme environment or defaults to production.
    static var apiBaseURL: String {
        #if DEBUG
        // Use Xcode scheme environment variable or fallback to production
        ProcessInfo.processInfo.environment["API_BASE_URL"] ?? "https://linxwell.app"
        #else
        "https://linxwell.app"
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

    /// Supabase anon key.
    static var supabaseAnonKey: String {
        Bundle.main.infoDictionary?["SupabaseAnonKey"] as? String ?? ""
    }
}
