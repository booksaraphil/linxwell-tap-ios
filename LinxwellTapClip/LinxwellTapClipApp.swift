import SwiftUI

@main
struct LinxwellTapClipApp: App {
    @State private var publicId: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let publicId {
                    WifiConnectView(publicId: publicId)
                } else {
                    ProgressView("Loading...")
                        .onAppear { parseFromLaunchURL() }
                }
            }
            // View-level modifier; it isn't available on Scene.
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                guard let url = activity.webpageURL else { return }
                publicId = extractPublicId(from: url)
            }
        }
    }

    /// Fallback: extract from process launch URL (Xcode testing via _XCAppClipURL).
    private func parseFromLaunchURL() {
        if let urlString = ProcessInfo.processInfo.environment["_XCAppClipURL"],
           let url = URL(string: urlString) {
            publicId = extractPublicId(from: url)
        }
    }

    /// Extract the 7-character public ID from /clip/{PUBLIC_ID}/wifi
    private func extractPublicId(from url: URL) -> String? {
        let components = url.pathComponents // e.g. ["/", "clip", "ABC1234", "wifi"]
        guard components.count >= 3,
              components[1] == "clip",
              components[2].count == 7 else { return nil }
        return components[2]
    }
}
