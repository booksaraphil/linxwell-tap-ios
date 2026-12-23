import SwiftUI
import UIKit
import StripePaymentSheet

@main
struct LinxwellTapApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session: SessionStore
    @State private var apiClient: APIClient
    @State private var locations: LocationStore
    @State private var pageLive: PageLiveStore
    @State private var auth: AuthManager
    @State private var features = FeatureManager()
    @State private var permissions = PermissionsManager()
    @State private var pageConfig = PageConfigStore()

    init() {
        let session = SessionStore()
        self._session = State(initialValue: session)
        let api = APIClient(session: session)
        self._apiClient = State(initialValue: api)
        self._locations = State(initialValue: LocationStore(api: api))
        self._pageLive = State(initialValue: PageLiveStore(api: api))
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
                    .environment(locations)
                    .environment(pageLive)
                    .environment(auth)
                    .environment(features)
                    .environment(permissions)
                    .environment(pageConfig)
                    .environment(appDelegate.push)
                    .tint(Theme.brandBlue)
                    // A bank's app returning to a payment.
                    .onOpenURL { StripeAPI.handleURLCallback(with: $0) }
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
