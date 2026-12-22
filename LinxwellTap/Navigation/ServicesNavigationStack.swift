import SwiftUI

/// Services tab navigation — menu list → menu editor, import.
struct ServicesNavigationStack: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.servicesPath) {
            ServicesListView()
                .navigationDestination(for: ServicesRoute.self) { route in
                    switch route {
                    case .menuDetail(let menuId):
                        ServiceMenuDetailView(menuId: menuId)
                    case .importServices(let menuId):
                        ServiceImportView(targetMenuId: menuId)
                    case .gallery:
                        GalleryView()
                    }
                }
        }
    }
}

enum ServicesRoute: Hashable {
    case menuDetail(menuId: String)
    case importServices(menuId: String? = nil)
    case gallery
}
