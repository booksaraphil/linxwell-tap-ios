import SwiftUI

// MARK: - Models (ports use-tap-shop.ts)

/// A product. Stands come with `variants` (their bases) and are bought as one of those: buying the
/// stand's own key as well would charge twice.
struct ShopProduct: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let description: String?
    let priceCents: Int
    let currency: String?
    let imageUrl: String?
    /// Stripe price lookup key: checkout identifies products by this, not `id`.
    let lookupKey: String?
    let variants: [ShopVariant]?

    var bases: [ShopVariant] { variants ?? [] }

    /// Bases by style, in the shop's order: "Wood Flat" has "Natural" and "Walnut".
    var styles: [(name: String, bases: [ShopVariant])] {
        var styles: [(name: String, bases: [ShopVariant])] = []
        for base in bases {
            if let index = styles.firstIndex(where: { $0.name == base.style }) {
                styles[index].bases.append(base)
            } else {
                styles.append((base.style, [base]))
            }
        }
        return styles
    }

    /// What goes in the cart, or nil if it can't be bought.
    func cartLine(base: ShopVariant?) -> ShopCartLine? {
        guard let key = bases.isEmpty ? lookupKey : base?.lookupKey else { return nil }
        return ShopCartLine(lookupKey: key, name: name, option: base?.name, priceCents: base?.priceCents ?? priceCents,
                            imageUrl: Self.photoURL(base?.imageUrl ?? imageUrl), stock: base?.stock)
    }

    var cartLines: [ShopCartLine] {
        bases.isEmpty ? [cartLine(base: nil)].compactMap { $0 } : bases.compactMap { cartLine(base: $0) }
    }

    var photoURL: String? { Self.photoURL(imageUrl) }

    /// The shop sends paths such as `/tap/stand.png`.
    private static func photoURL(_ path: String?) -> String? {
        guard let path = path?.nilIfBlank else { return nil }
        return path.hasPrefix("/") ? Configuration.tapWebURL + path : path
    }
}

/// A stand's base, such as "Wood Flat — Walnut". Its price is the whole stand's.
struct ShopVariant: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let description: String?
    let priceCents: Int
    let imageUrl: String?
    let lookupKey: String?
    /// Nil when stock isn't tracked.
    let stockQuantity: Int?
    let inStock: Bool

    var stock: Int? { inStock ? stockQuantity : 0 }
    var style: String { nameParts.first ?? name }
    var finish: String { nameParts.count > 1 ? nameParts[1] : name }
    private var nameParts: [String] { name.components(separatedBy: "—").map(\.trimmed) }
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

// MARK: - Products (shop/index.tsx)

struct ShopProductsView: View {
    @Environment(APIClient.self) private var api
    @Environment(AppRouter.self) private var router
    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var products: [ShopProduct] = []
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var cart = ShopCart()
    @State private var isCartPresented = false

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
                    ProductRow(product: product, cart: cart)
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
            if !cart.lines.isEmpty { cartBar }
        }
        .refreshable { await load() }
        .task { if !hasLoaded { await load() } }
        // Reload afterwards: something may have sold out meanwhile.
        .sheet(isPresented: $isCartPresented, onDismiss: { Task { await load() } }) {
            ShopCartView(cart: cart, checkout: ShopCheckout(api: api)) {
                isCartPresented = false
                if session.isSignedIn { router.shopPath = [.orders] }
            }
        }
    }

    private var cartBar: some View {
        VStack(spacing: 12) {
            HStack {
                Text(t("tapMobile.shop.totalItemCount", ["count": cart.count])).font(.subheadline.bold())
                Spacer()
                Text(shopPrice(cart.subtotalCents)).font(.headline).monospacedDigit()
            }
            Button(t("tapMobile.shop.viewCart", default: "View cart")) { isCartPresented = true }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(16)
        .background(.bar)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let response: ProductsResponse = try await api.get(APIRoutes.Shop.products)
            products = response.products
            cart.refresh(from: products)
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

}

/// Ports `ProductCard`: photo, description, base picker, price and add / stepper.
private struct ProductRow: View {
    let product: ShopProduct
    let cart: ShopCart
    @Environment(SessionStore.self) private var session
    @State private var expanded = false
    @State private var chosenId: String?

    /// The first in stock until one is chosen.
    private var base: ShopVariant? {
        product.bases.first { $0.id == chosenId } ?? product.bases.first(where: \.inStock) ?? product.bases.first
    }

    private var descriptionLines: [String] {
        // Not `separator: "\n"`: the shop sends "\r\n", which Swift treats as one other character.
        (product.description ?? "").split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmed.isEmpty }
    }

    var body: some View {
        let line = product.cartLine(base: base)
        VStack(alignment: .leading, spacing: 12) {
            if let photo = product.photoURL {
                RemoteImage(url: photo, contentMode: .fit)
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(product.name).font(.headline)
                Spacer()
                Text(shopPrice(base?.priceCents ?? product.priceCents, product.currency)).font(.headline).monospacedDigit()
            }

            description
            if let base { basePicker(base) }

            if let line {
                if line.maxQuantity <= 0 {
                    Text(t("tapMobile.shop.soldOut", default: "Sold out")).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    // The website only takes these from signed-in users.
                    if session.isSignedIn { RestockForm(lookupKey: line.lookupKey).id(line.lookupKey) }
                } else {
                    buyControls(line)
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var description: some View {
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
    }

    private func basePicker(_ base: ShopVariant) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("tapMobile.shop.chooseBase", default: "Choose your base")).font(.subheadline.bold())
            chips(product.styles.map { style in
                Chip(id: style.name, label: style.name, isSoldOut: !style.bases.contains(where: \.inStock), isSelected: style.name == base.style) {
                    chosenId = (style.bases.first(where: \.inStock) ?? style.bases.first)?.id
                }
            })
            Text(t("tapMobile.shop.finish", default: "Finish")).font(.caption).foregroundStyle(.secondary)
            chips(product.bases.filter { $0.style == base.style }.map { option in
                Chip(id: option.id, label: option.finish, isSoldOut: !option.inStock, isSelected: option.id == base.id) {
                    chosenId = option.id
                }
            })
            if let description = base.description?.nilIfBlank {
                Text(description).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private struct Chip: Identifiable {
        let id: String
        let label: String
        let isSoldOut: Bool
        let isSelected: Bool
        let choose: () -> Void
    }

    private func chips(_ chips: [Chip]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
            ForEach(chips) { chip in
                Button(action: chip.choose) {
                    VStack(spacing: 2) {
                        Text(chip.label).font(.footnote.weight(.medium))
                        if chip.isSoldOut { Text(t("tapMobile.shop.soldOut", default: "Sold out")).font(.caption2) }
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(chip.isSelected ? Color.white : chip.isSoldOut ? Color.secondary : Color.primary)
                    .background(chip.isSelected ? (chip.isSoldOut ? Color.gray : Theme.brandBlue) : Color(uiColor: .tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(chip.isSelected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func buyControls(_ line: ShopCartLine) -> some View {
        let quantity = cart.quantity(of: line.lookupKey)
        if quantity == 0 {
            Button(t("tapMobile.shop.addToCartButton")) { cart.add(line) }
                .buttonStyle(.borderedProminent)
                .disabled(!cart.canAdd(line))
        } else {
            HStack {
                Stepper(value: Binding(get: { quantity }, set: { cart.setQuantity($0, of: line.lookupKey) }),
                        in: 0...max(line.maxQuantity, quantity)) {
                    Text("\(quantity)").monospacedDigit()
                }
                .fixedSize()
                Spacer()
                Text(shopPrice(line.priceCents * quantity, product.currency))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
    }
}

/// "Email me when it's back" for a sold-out base.
private struct RestockForm: View {
    private struct RestockRequest: Encodable { let email: String; let lookupKey: String }

    let lookupKey: String
    @Environment(APIClient.self) private var api
    @Environment(AuthManager.self) private var auth
    @State private var email = ""
    @State private var isSending = false
    @State private var isSent = false
    @State private var errorMessage: String?

    var body: some View {
        if isSent {
            Label(t("tapMobile.shop.notifySent", default: "We'll email you when it's back."), systemImage: "bell.fill")
                .font(.footnote).foregroundStyle(.green)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                TextField(t("tapMobile.shopCheckout.emailLabel", default: "Email"), text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                Button(t("tapMobile.shop.notifyMe", default: "Email me when it's back")) { Task { await send() } }
                    .buttonStyle(.bordered)
                    .disabled(!email.contains("@") || isSending)
                if let errorMessage { Text(errorMessage).font(.caption).foregroundStyle(.red) }
            }
            .onAppear { if email.isEmpty { email = auth.email } }
        }
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            try await api.send(APIRoutes.Shop.restockNotify, method: .post, body: RestockRequest(email: email.trimmed, lookupKey: lookupKey))
            isSent = true
        } catch {
            errorMessage = error.localizedDescription
        }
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
            let response: OrdersResponse = try await api.get(APIRoutes.Shop.orders)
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
                Text(shopPrice(order.totalCents, order.currency)).font(.headline).monospacedDigit()
            }
            ForEach(order.items) { item in
                HStack {
                    Text(itemLabel(item)).lineLimit(2)
                    Spacer()
                    Text(shopPrice(item.unitPriceCents * item.quantity, order.currency)).monospacedDigit()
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
