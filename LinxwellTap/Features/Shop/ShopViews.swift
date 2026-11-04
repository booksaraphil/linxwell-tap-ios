import SwiftUI

/// Product catalogue — matches shop/index.tsx
struct ShopProductsView: View {
    var body: some View {
        List {
            Text("Products will appear here")
                .foregroundStyle(Theme.textSecondary)
        }
        .navigationTitle("Shop")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: ShopRoute.orders) {
                    Image(systemName: "shippingbox")
                }
            }
        }
    }
}

/// Order list — matches shop/orders.tsx
struct ShopOrdersView: View {
    var body: some View {
        Text("Orders")
            .navigationTitle("Orders")
        // TODO: Order list with status filter
    }
}
