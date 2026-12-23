import SwiftUI
import StripePaymentSheet

func shopPrice(_ cents: Int, _ currency: String? = nil) -> String {
    Formatting.currency(minorUnits: cents, code: currency ?? "gbp")
}

/// Cart, then delivery details, then review and pay.
struct ShopCartView: View {
    enum Step: Hashable { case delivery, review }

    let cart: ShopCart
    @State var checkout: ShopCheckout
    /// Called when the user leaves the "Order placed" screen.
    let onComplete: () -> Void

    @Environment(AuthManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(cart.lines) { line in
                        CartRow(line: line) { cart.setQuantity($0, of: line.lookupKey) }
                    }
                } footer: {
                    if !cart.lines.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(t("tapMobile.shop.shippingNote", default: "Delivery is free in the UK and added at checkout elsewhere."))
                            NonRefundableNote()
                        }
                    }
                }
            }
            .overlay {
                if cart.lines.isEmpty {
                    ContentUnavailableView(t("tapMobile.shop.cartEmpty", default: "Your cart is empty"), systemImage: "bag")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !cart.lines.isEmpty {
                    VStack(spacing: 12) {
                        SummaryRow(t("tapMobile.shopCheckout.subtotal", default: "Subtotal"), cents: cart.subtotalCents).font(.headline)
                        Button(t("tapMobile.shop.checkoutButton")) { path = [.delivery] }
                            .buttonStyle(PrimaryButtonStyle())
                            .opacity(cart.canCheckOut ? 1 : 0.5)
                            .disabled(!cart.canCheckOut)
                            .accessibilityLabel(t("tapMobile.shop.checkoutAccessibility"))
                    }
                    .padding(16)
                    .background(.bar)
                }
            }
            .navigationTitle(t("tapMobile.shop.yourCart", default: "Your cart"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("mobile.common.close")) { dismiss() }
                }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .delivery: DeliveryView(cart: cart, checkout: checkout) { path = [.delivery, .review] }
                case .review: ReviewView(cart: cart, checkout: checkout, onComplete: onComplete)
                }
            }
        }
        // On the whole sheet, so moving between its screens doesn't cancel it.
        .task { await checkout.prefill(email: auth.email, name: auth.fullName) }
        .interactiveDismissDisabled(checkout.isWorking || (!path.isEmpty && !checkout.isPaid))
    }
}

private struct CartRow: View {
    let line: ShopCartLine
    let setQuantity: (Int) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RemoteImage(url: line.imageUrl, contentMode: .fit)
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(line.name).font(.subheadline.weight(.medium))
                if let option = line.option {
                    Text(option).font(.caption).foregroundStyle(.secondary)
                }
                if let problem = line.problem {
                    Text(problem).font(.caption.weight(.medium)).foregroundStyle(.red)
                }
                HStack {
                    Stepper(value: Binding(get: { line.quantity }, set: setQuantity), in: 0...max(line.maxQuantity, line.quantity)) {
                        Text("\(line.quantity)").monospacedDigit()
                    }
                    .fixedSize()
                    Spacer()
                    Text(shopPrice(line.totalCents)).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                .padding(.top, 8)
            }
        }
        .padding(.vertical, 4)
        .swipeActions {
            Button(t("mobile.common.delete"), role: .destructive) { setQuantity(0) }
        }
    }
}

// MARK: - Delivery

private struct DeliveryView: View {
    let cart: ShopCart
    @Bindable var checkout: ShopCheckout
    let onContinue: () -> Void

    @State private var errorMessage: String?

    private var country: String { checkout.details.country }

    var body: some View {
        Form {
            Section(t("tapMobile.shopCheckout.deliveryHeader", default: "Delivery address")) {
                TextField(t("tapMobile.shopCheckout.emailLabel", default: "Email"), text: $checkout.details.email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField(t("tapMobile.shopCheckout.nameLabel", default: "Full name"), text: $checkout.details.name)
                    .textContentType(.name)
                TextField(t("tapMobile.shopCheckout.line1Label", default: "Address line 1"), text: $checkout.details.line1)
                    .textContentType(.streetAddressLine1)
                TextField(t("tapMobile.shopCheckout.line2Label", default: "Address line 2 (optional)"), text: $checkout.details.line2)
                    .textContentType(.streetAddressLine2)
                TextField(t("tapMobile.shopCheckout.cityLabel", default: "Town or city"), text: $checkout.details.city)
                    .textContentType(.addressCity)
                TextField(t("tapMobile.shopCheckout.postcodeLabel", default: "Postcode"), text: $checkout.details.postcode)
                    .textContentType(.postalCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                NavigationLink {
                    CountryPicker(selection: $checkout.details.country)
                } label: {
                    LabeledContent(t("tapMobile.shopCheckout.countryLabel", default: "Country"), value: ShopDelivery.name(country))
                }
            }

            Section {
                TextField(t("tapMobile.shopCheckout.companyLabel", default: "Company name"), text: $checkout.details.companyName)
                    .textContentType(.organizationName)
                TextField(t("tapMobile.shopCheckout.vatNumberLabel", default: "VAT number"), text: $checkout.details.vatNumber)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                TextField(t("tapMobile.shopCheckout.poNumberLabel", default: "PO number"), text: $checkout.details.poNumber)
                    .autocorrectionDisabled()
            } header: {
                Text(t("tapMobile.shopCheckout.businessHeader", default: "Business details (optional)"))
            }

            OrderSummary(cart: cart, checkout: checkout, showsDiscount: false)
        }
        .disabled(checkout.isWorking)
        .safeAreaInset(edge: .bottom) {
            Button {
                Task { await prepare() }
            } label: {
                if checkout.isWorking {
                    ProgressView().tint(.white)
                } else {
                    Text(t("tapMobile.shopCheckout.continueButton", default: "Continue to payment"))
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .opacity(checkout.details.isComplete ? 1 : 0.5)
            .disabled(!checkout.details.isComplete || checkout.isWorking)
            .padding(16)
            .background(.bar)
        }
        .navigationTitle(t("tapMobile.shopCheckout.deliveryTitle", default: "Delivery"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(checkout.isWorking)
        .errorAlert($errorMessage, title: t("tapMobile.shop.errorTitle"))
    }

    private func prepare() async {
        do {
            try await checkout.prepare(cart.lines)
            onContinue()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? t("tapMobile.shop.errorCheckoutBody")
        }
    }
}

private struct CountryPicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        List {
            if search.trimmed.isEmpty {
                Section { rows(ShopDelivery.commonCountries) }
                Section { rows(ShopDelivery.sortedOtherCountries) }
            } else {
                rows((ShopDelivery.commonCountries + ShopDelivery.sortedOtherCountries).filter {
                    ShopDelivery.name($0).localizedStandardContains(search.trimmed)
                })
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle(t("tapMobile.shopCheckout.countryLabel", default: "Country"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func rows(_ countries: [String]) -> some View {
        ForEach(countries, id: \.self) { country in
            Button {
                selection = country
                dismiss()
            } label: {
                HStack {
                    Text(ShopDelivery.name(country)).foregroundStyle(Color.primary)
                    Spacer()
                    if country == selection { Image(systemName: "checkmark") }
                }
            }
            .accessibilityAddTraits(country == selection ? .isSelected : [])
        }
    }
}

// MARK: - Review and pay

private struct ReviewView: View {
    let cart: ShopCart
    let checkout: ShopCheckout
    let onComplete: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var promoCode = ""
    @State private var isPaying = false
    @State private var errorMessage: String?

    var body: some View {
        if checkout.isPaid {
            OrderPlacedView(isSignedIn: session.isSignedIn, email: checkout.details.email.trimmed, onComplete: onComplete)
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            Section {
                Text(checkout.details.summary)
                Button(t("mobile.common.edit")) { dismiss() }
            } header: {
                Text(t("tapMobile.shopCheckout.deliverTo", default: "Deliver to"))
            }

            // The website only accepts codes from signed-in users.
            if session.isSignedIn {
                Section(t("tapMobile.shopCheckout.promoHeader", default: "Promo code")) {
                    if let discount = checkout.discount {
                        LabeledContent(discount.promoCode, value: discount.discountLabel)
                        Button(t("tapMobile.shopCheckout.removePromo", default: "Remove code"), role: .destructive) {
                            run { try await checkout.removeDiscount() }
                        }
                    } else {
                        HStack {
                            TextField(t("tapMobile.shopCheckout.promoPlaceholder", default: "Enter a code"), text: $promoCode)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                            Button(t("tapMobile.shopCheckout.applyPromo", default: "Apply")) {
                                run {
                                    try await checkout.apply(code: promoCode)
                                    promoCode = ""
                                }
                            }
                            .disabled(promoCode.trimmed.isEmpty)
                        }
                    }
                }
            }

            OrderSummary(cart: cart, checkout: checkout, showsDiscount: true)
        }
        .disabled(checkout.isWorking)
        .safeAreaInset(edge: .bottom) { payButton }
        .navigationTitle(t("tapMobile.shopCheckout.reviewTitle", default: "Review and pay"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(checkout.isWorking)
        .errorAlert($errorMessage, title: t("tapMobile.shop.errorTitle"))
    }

    @ViewBuilder private var payButton: some View {
        if let paymentSheet = checkout.paymentSheet {
            VStack(spacing: 8) {
                NonRefundableNote().font(.caption2).foregroundStyle(.secondary)
                Button {
                    isPaying = true
                } label: {
                    if checkout.isWorking {
                        ProgressView().tint(.white)
                    } else {
                        Text("\(t("tapMobile.shopCheckout.payButton", default: "Pay")) \(shopPrice(checkout.totalCents(subtotal: cart.subtotalCents)))")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(checkout.isWorking || isPaying)
            }
            .padding(16)
            .background(.bar)
            .paymentSheet(isPresented: $isPaying, paymentSheet: paymentSheet, onCompletion: finish)
        }
    }

    private func finish(_ result: PaymentSheetResult) {
        switch result {
        case .completed:
            withAnimation { checkout.markPaid() }
            cart.clear()
        case .canceled:
            break // Pay opens the same payment again.
        case .failed(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { errorMessage = error.localizedDescription }
        }
    }
}

private struct OrderPlacedView: View {
    let isSignedIn: Bool
    let email: String
    let onComplete: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(t("tapMobile.shopCheckout.successTitle", default: "Order placed")).font(.title2.bold())
            Text(isSignedIn
                 ? t("tapMobile.shopCheckout.successBody",
                     default: "Thanks! We'll review your order and start production. It will appear in Orders in a moment.")
                 : t("tapMobile.shopCheckout.successGuestBody",
                     default: "Thanks! We'll review your order and start production. Your receipt will be sent to {email}.")
                    .replacingOccurrences(of: "{email}", with: email))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            Button(isSignedIn ? t("tapMobile.shopCheckout.viewOrdersButton", default: "View orders") : t("mobile.common.done"),
                   action: onComplete)
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
        .navigationBarBackButtonHidden()
    }
}

// MARK: - Shared parts

private struct OrderSummary: View {
    let cart: ShopCart
    let checkout: ShopCheckout
    let showsDiscount: Bool

    private var country: String { checkout.details.country }

    var body: some View {
        Section {
            ForEach(cart.lines) { line in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(line.name) × \(line.quantity)")
                        if let option = line.option {
                            Text(option).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(shopPrice(line.totalCents)).monospacedDigit()
                }
            }
            SummaryRow(t("tapMobile.shopCheckout.subtotal", default: "Subtotal"), cents: cart.subtotalCents)
            if showsDiscount, let discount = checkout.discount {
                SummaryRow(discount.discountLabel, cents: -discount.discountCents).foregroundStyle(.green)
            }
            SummaryRow(deliveryLabel, cents: ShopDelivery.cents(country))
            SummaryRow(t("tapMobile.shop.totalLabel"), cents: checkout.totalCents(subtotal: cart.subtotalCents)).font(.headline)
        } header: {
            Text(t("tapMobile.shopCheckout.summaryHeader", default: "Order summary"))
        } footer: {
            Text(t("tapMobile.shopCheckout.chargedInGbp", default: "Charged in pounds (GBP)."))
        }
    }

    private var deliveryLabel: String {
        switch ShopDelivery.zone(country) {
        case .uk: t("tapMobile.shopCheckout.deliveryUK", default: "UK delivery")
        case .europe: t("tapMobile.shopCheckout.deliveryEurope", default: "Europe delivery")
        case .world: t("tapMobile.shopCheckout.deliveryWorld", default: "International delivery")
        }
    }
}

private struct SummaryRow: View {
    let label: String
    let cents: Int

    init(_ label: String, cents: Int) {
        self.label = label
        self.cents = cents
    }

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(shopPrice(cents)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NonRefundableNote: View {
    var body: some View {
        Text(t("tapMobile.shop.nonRefundableNotice", default: "Custom-branded hardware is non-refundable once production begins."))
    }
}
