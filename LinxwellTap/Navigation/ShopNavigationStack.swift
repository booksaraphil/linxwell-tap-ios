import SwiftUI

/// Shop tab navigation — products and orders.
struct ShopNavigationStack: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.shopPath) {
            ShopProductsView()
                .navigationDestination(for: ShopRoute.self) { route in
                    switch route {
                    case .orders:
                        ShopOrdersView()
                    }
                }
        }
    }
}

enum ShopRoute: Hashable {
    case orders
}
