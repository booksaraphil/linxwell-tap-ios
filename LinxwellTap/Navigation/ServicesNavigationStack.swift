import SwiftUI

/// Services tab navigation — menu list → menu detail, import.
struct ServicesNavigationStack: View {
    var body: some View {
        NavigationStack {
            ServicesListView()
                .navigationDestination(for: ServicesRoute.self) { route in
                    switch route {
                    case .menuDetail(let menuId):
                        ServiceMenuDetailView(menuId: menuId)
                    case .importServices:
                        ServiceImportView()
                    }
                }
        }
    }
}

enum ServicesRoute: Hashable {
    case menuDetail(menuId: String)
    case importServices
}
