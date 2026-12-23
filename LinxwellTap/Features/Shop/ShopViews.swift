import SwiftUI

// MARK: - Models (ports use-tap-shop.ts)

struct ShopProduct: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let description: String?
    let priceCents: Int
    let currency: String?
    let imageUrl: String?
    let category: String?
    /// Stripe price lookup key — checkout identifies products by this, not `id`.
    /// Products without one can't be purchased (web disables them too).
    let lookupKey: String?

    var currencyCode: String { currency ?? "gbp" }
}

struct ShopOrder: Decodable, Identifiable, Hashable {
    struct Item: Decodable, Hashable, Identifiable {
        let id: String
        let quantity: Int
        let unitPriceCents: Int
        let productName: String?
    }

    /// Captured by Stripe Checkout and stored by the `checkout.session.completed` webhook.
    struct ShippingAddress: Decodable, Hashable {
        let name: String?
        let line1: String?
        let line2: String?
        let city: String?
        let postcode: String?

        /// Mirrors web: line1, line2, city, postcode joined with commas.
        var formatted: String? {
            [line1, line2, city, postcode].compactMap { $0?.nilIfBlank }.joined(separator: ", ").nilIfBlank
        }
    }

    let id: String
    let status: String
    let totalCents: Int
    let currency: String?
    let createdAt: String?
    let shippingAddress: ShippingAddress?
    let items: [Item]
}

private struct ProductsResponse: Decodable { let products: [ShopProduct] }
private struct OrdersResponse: Decodable { let orders: [ShopOrder] }

/// Server rejects quantities outside 1–20 per line item.
private let maxQuantityPerItem = 20

private func formatPrice(_ cents: Int, _ currency: String?) -> String {
    Formatting.currency(minorUnits: cents, code: currency ?? "gbp")
}

// MARK: - Products (shop/index.tsx)

struct ShopProductsView: View {
    @Environment(APIClient.self) private var api
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL

    @State private var products: [ShopProduct] = []
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var cart: [String: Int] = [:]
    @State private var isCheckoutPresented = false

    private var cartItems: [ShopCartLine] {
        products.compactMap { product in
            guard let qty = cart[product.id], qty > 0 else { return nil }
            return ShopCartLine(product: product, quantity: min(qty, maxQuantityPerItem))
        }
    }

    var body: some View {
        List {
            Section {
                Button {
                    if let url = URL(string: "mailto:hello@linxwell.co.uk?subject=Bespoke%20QR%20Setup") { openURL(url) }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t("tapMobile.shop.bespokeTitle")).font(.subheadline.bold()).foregroundStyle(.primary)
                        Text(t("tapMobile.shop.bespokeBody")).font(.caption).foregroundStyle(.secondary)
                        Text(t("tapMobile.shop.bespokeContactLink")).font(.caption.weight(.medium))
                    }
                    .padding(.vertical, 4)
                }
            }

            ForEach(products) { product in
                Section {
                    ProductRow(product: product, quantity: Binding(
                        get: { cart[product.id] ?? 0 },
                        set: { cart[product.id] = $0 > 0 ? $0 : nil }
                    ))
                }
            }
        }
        .navigationTitle(t("tapMobile.shop.headerTitle"))
        .businessSwitcher()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: ShopRoute.orders) { Image(systemName: "doc.text") }
                    .accessibilityLabel(t("tapMobile.shop.ordersAccessibility"))
            }
        }
        .overlay {
            if hasLoaded && products.isEmpty {
                ContentUnavailableView(t("tapMobile.shop.emptyTitle"), systemImage: "bag")
            }
        }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: loadError) { await load() }
        .safeAreaInset(edge: .bottom) {
            if !cartItems.isEmpty { cartSummary }
        }
        .refreshable { await load() }
        .task { if !hasLoaded { await load() } }
        .sheet(isPresented: $isCheckoutPresented) {
            NavigationStack {
                ShopCheckoutView(lines: cartItems) {
                    // Paid: empty the cart and show the new order.
                    cart = [:]
                    isCheckoutPresented = false
                    router.shopPath = [.orders]
                }
            }
        }
    }

    private var cartSummary: some View {
        let totalCents = cartItems.reduce(0) { $0 + $1.product.priceCents * $1.quantity }
        let totalItems = cartItems.reduce(0) { $0 + $1.quantity }
        return VStack(spacing: 8) {
            ForEach(cartItems, id: \.product.id) { item in
                HStack {
                    Text("\(item.product.name) × \(item.quantity)").lineLimit(1)
                    Spacer()
                    Text(formatPrice(item.product.priceCents * item.quantity, item.product.currency)).monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            HStack {
                Text(t("tapMobile.shop.totalItemCount", ["count": totalItems])).font(.subheadline.bold())
                Spacer()
                Text(formatPrice(totalCents, cartItems.first?.product.currency)).font(.headline).monospacedDigit()
            }
            Button(t("tapMobile.shop.checkoutButton")) { isCheckoutPresented = true }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityLabel(t("tapMobile.shop.checkoutAccessibility"))
            Text(t("tapMobile.shop.nonRefundableNotice",
                   default: "Custom-branded hardware is non-refundable once production begins."))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(.bar)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let response: ProductsResponse = try await api.get("/api/shop/products")
            products = response.products
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

}

/// Ports `ProductCard`: image, name + price, collapsible description, add / stepper.
private struct ProductRow: View {
    let product: ShopProduct
    @Binding var quantity: Int
    @State private var expanded = false

    private var descriptionLines: [String] {
        (product.description ?? "").split(separator: "\n").map(String.init).filter { !$0.trimmed.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let image = product.imageUrl {
                RemoteImage(url: image)
                    .frame(height: 180)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(product.name).font(.headline)
                Spacer()
                Text(formatPrice(product.priceCents, product.currency)).font(.headline).monospacedDigit()
            }

            if let first = descriptionLines.first {
                VStack(alignment: .leading, spacing: 4) {
                    Text(first).lineLimit(expanded ? nil : 2)
                    if expanded {
                        ForEach(Array(descriptionLines.dropFirst().enumerated()), id: \.offset) { _, line in
                            Text(line).padding(.leading, line.hasPrefix("•") || line.hasPrefix("-") ? 8 : 0)
                        }
                    }
                    if descriptionLines.count > 1 {
                        Button(expanded ? t("tapMobile.shop.showLessButton") : t("tapMobile.shop.readMoreButton")) {
                            withAnimation { expanded.toggle() }
                        }
                        .font(.caption.weight(.medium))
                        .buttonStyle(.borderless)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if quantity == 0 {
                Button(t("tapMobile.shop.addToCartButton")) { quantity = 1 }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Checkout can't reference a product without a Stripe lookup key.
                    .disabled(product.lookupKey == nil)
            } else {
                HStack {
                    Stepper(value: $quantity, in: 0...maxQuantityPerItem) {
                        Text("\(quantity)").monospacedDigit()
                    }
                    .fixedSize()
                    Spacer()
                    Text(formatPrice(product.priceCents * quantity, product.currency))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Orders (shop/orders.tsx)

struct ShopOrdersView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session

    @State private var orders: [ShopOrder] = []
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?

    var body: some View {
        List(orders) { order in
            OrderRow(order: order)
        }
        .navigationTitle(t("tapMobile.shopOrders.headerTitle"))
        .overlay {
            if hasLoaded && orders.isEmpty {
                ContentUnavailableView {
                    Label(t("tapMobile.shopOrders.emptyTitle"), systemImage: "shippingbox")
                } description: {
                    Text(t("tapMobile.shopOrders.emptyBody"))
                }
            }
        }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: loadError) { await load() }
        .refreshable { await load() }
        .task(id: session.tenantId) { await load() }
    }

    private func load() async {
        guard session.hasTenant else {
            orders = []
            hasLoaded = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let response: OrdersResponse = try await api.get("/api/shop/orders")
            orders = response.orders
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }
}

private struct OrderRow: View {
    let order: ShopOrder

    private var status: (label: String, variant: StatusVariant) {
        switch order.status {
        case "paid": (t("tapMobile.shopOrders.statusPaid"), .info)
        case "pending_review": (t("tapMobile.shopOrders.statusPendingReview", default: "In review"), .pending)
        case "in_production": (t("tapMobile.shopOrders.statusInProduction", default: "In production"), .info)
        case "shipped": (t("tapMobile.shopOrders.statusShipped"), .info)
        case "delivered": (t("tapMobile.shopOrders.statusDelivered"), .success)
        case "cancelled": (t("tapMobile.shopOrders.statusCancelled"), .neutral)
        case "pending": (t("tapMobile.shopOrders.statusPending"), .pending)
        default: (order.status.capitalizedFirst, .pending)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                StatusPill(label: status.label, variant: status.variant)
                Spacer()
                Text(formatPrice(order.totalCents, order.currency)).font(.headline).monospacedDigit()
            }
            ForEach(order.items) { item in
                HStack {
                    Text(itemLabel(item)).lineLimit(2)
                    Spacer()
                    Text(formatPrice(item.unitPriceCents * item.quantity, order.currency)).monospacedDigit()
                }
                .font(.subheadline)
            }
            if let address = order.shippingAddress?.formatted {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("tapMobile.shopOrders.shipTo", default: "Ship to")).foregroundStyle(.tertiary)
                    Text(address).foregroundStyle(.secondary)
                }
                .font(.caption)
            }
            Text(Formatting.relative(order.createdAt)).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func itemLabel(_ item: ShopOrder.Item) -> String {
        var label = item.productName ?? t("tapMobile.shopOrders.itemNameFallback")
        if item.quantity > 1 { label += " × \(item.quantity)" }
        return label
    }
}
