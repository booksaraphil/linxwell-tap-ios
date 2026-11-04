import SwiftUI

/// Shop tab navigation — products and orders.
struct ShopNavigationStack: View {
    var body: some View {
        NavigationStack {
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
