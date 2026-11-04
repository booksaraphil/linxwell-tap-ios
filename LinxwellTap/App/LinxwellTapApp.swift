import SwiftUI

@main
struct LinxwellTapApp: App {
    @State private var session = SessionStore()
    @State private var apiClient: APIClient

    init() {
        let session = SessionStore()
        self._session = State(initialValue: session)
        self._apiClient = State(initialValue: APIClient(session: session))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(apiClient)
        }
    }
}
