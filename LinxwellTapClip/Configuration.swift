import Foundation

/// App Clip configuration — lightweight, no Clerk/Supabase dependencies.
enum Configuration {
    static var apiBaseURL: String {
        #if DEBUG
        ProcessInfo.processInfo.environment["API_BASE_URL"] ?? "https://linxwell.app"
        #else
        "https://linxwell.app"
        #endif
    }
}
