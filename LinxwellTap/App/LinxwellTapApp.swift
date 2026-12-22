import SwiftUI
import UIKit

@main
struct LinxwellTapApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session: SessionStore
    @State private var apiClient: APIClient
    @State private var auth: AuthManager
    @State private var features = FeatureManager()
    @State private var permissions = PermissionsManager()
    @State private var pageConfig = PageConfigStore()
    @State private var gallery: GalleryStore

    init() {
        let session = SessionStore()
        self._session = State(initialValue: session)
        let apiClient = APIClient(session: session)
        self._apiClient = State(initialValue: apiClient)
        self._gallery = State(initialValue: GalleryStore(backend: LiveGalleryBackend(api: apiClient)))
        self._auth = State(initialValue: AuthManager(session: session))
    }

    var body: some Scene {
        WindowGroup {
            if Configuration.isRunningTests {
                Color.clear
            } else {
                RootView()
                    .environment(session)
                    .environment(apiClient)
                    .environment(auth)
                    .environment(features)
                    .environment(permissions)
                    .environment(pageConfig)
                    .environment(gallery)
                    .environment(appDelegate.push)
                    .tint(Theme.brandBlue)
            }
        }
    }
}

/// Receives APNs callbacks and forwards them to `PushNotificationManager`.
final class AppDelegate: NSObject, UIApplicationDelegate {
    let push = PushNotificationManager()

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        push.didRegisterForRemoteNotifications(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[Push] APNs registration failed: \(error)")
    }
}
