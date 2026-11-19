import SwiftUI
import StripePaymentSheet

// MARK: - Models

/// A product + quantity from the shop cart.
struct ShopCartLine: Hashable {
    let product: ShopProduct
    let quantity: Int
}

/// Delivery address form. UK only — matches the web Checkout's allowed countries.
private struct ShippingForm: Equatable {
    var name = ""
    var line1 = ""
    var line2 = ""
    var city = ""
    var postcode = ""

    var isComplete: Bool {
        [name, line1, city, postcode].allSatisfy { !$0.trimmed.isEmpty }
    }
}

private struct PaymentIntentBody: Encodable {
    struct Item: Encodable { let lookupKey: String; let quantity: Int }
    struct Shipping: Encodable {
        let name: String
        let line1: String
        let line2: String?
        let city: String
        let postcode: String
    }
    let items: [Item]
    let shipping: Shipping
}

/// `POST /api/shop/payment-intent` response — VAT-inclusive quote + PaymentSheet secrets.
private struct PaymentQuote: Decodable {
    let clientSecret: String
    let paymentIntentId: String
    let publishableKey: String
    let currency: String
    let subtotalCents: Int
    let taxCents: Int
    let taxInclusive: Bool
    let totalCents: Int
}

// MARK: - Checkout

/// Native hardware checkout: delivery address → VAT quote → Stripe PaymentSheet
/// (cards, plus Apple Pay when `ApplePayMerchantID` is configured).
///
/// The order itself is created by the backend's `payment_intent.succeeded`
/// webhook, so it can take a few seconds to appear in Orders after paying.
struct ShopCheckoutView: View {
    let lines: [ShopCartLine]
    /// Called when the user leaves the success screen.
    let onComplete: () -> Void

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    @State private var address = ShippingForm()
    @State private var didPrefill = false
    @State private var quote: PaymentQuote?
    /// The address the current quote/PaymentIntent was created for.
    @State private var quotedAddress: ShippingForm?
    @State private var paymentSheet: PaymentSheet?
    @State private var isPaymentSheetPresented = false
    @State private var isPreparing = false
    @State private var isComplete = false
    @State private var errorMessage: String?
    @State private var showSubscriptionRequired = false

    private var currency: String? { lines.first?.product.currency }
    private var subtotalCents: Int { lines.reduce(0) { $0 + $1.product.priceCents * $1.quantity } }
    /// A quote is only valid for the address it was calculated for (VAT depends on it).
    private var currentQuote: PaymentQuote? { quotedAddress == address ? quote : nil }

    var body: some View {
        Group {
            if isComplete {
                successView
            } else {
                form
            }
        }
        .navigationTitle(t("tapMobile.shopCheckout.title", default: "Checkout"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isComplete {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("mobile.common.cancel", default: "Cancel")) { dismiss() }
                }
            }
        }
        .background {
            if let paymentSheet {
                Color.clear.paymentSheet(
                    isPresented: $isPaymentSheetPresented,
                    paymentSheet: paymentSheet,
                    onCompletion: handlePaymentResult
                )
            }
        }
        .task { await prefillAddress() }
        .interactiveDismissDisabled(isPreparing)
        .alert(t("tapMobile.shop.subscriptionRequiredTitle", default: "Subscription required"), isPresented: $showSubscriptionRequired) {
            Button(t("mobile.common.close"), role: .cancel) {}
        } message: {
            Text(t("tapMobile.shop.subscriptionRequiredBody",
                   default: "You need an active Tap subscription to purchase hardware. Subscribe first from Settings."))
        }
        .errorAlert($errorMessage, title: t("tapMobile.shop.errorTitle"))
    }

    // MARK: Form

    private var form: some View {
        Form {
            Section {
                TextField(t("tapMobile.shopCheckout.nameLabel", default: "Full name"), text: $address.name)
                    .textContentType(.name)
                TextField(t("tapMobile.shopCheckout.line1Label", default: "Address line 1"), text: $address.line1)
                    .textContentType(.streetAddressLine1)
                TextField(t("tapMobile.shopCheckout.line2Label", default: "Address line 2 (optional)"), text: $address.line2)
                    .textContentType(.streetAddressLine2)
                TextField(t("tapMobile.shopCheckout.cityLabel", default: "Town or city"), text: $address.city)
                    .textContentType(.addressCity)
                TextField(t("tapMobile.shopCheckout.postcodeLabel", default: "Postcode"), text: $address.postcode)
                    .textContentType(.postalCode)
                    .textInputAutocapitalization(.characters)
            } header: {
                Text(t("tapMobile.shopCheckout.deliveryHeader", default: "Delivery address"))
            } footer: {
                Text(t("tapMobile.shopCheckout.deliveryFooter", default: "We currently deliver to the United Kingdom only."))
            }
            .disabled(isPreparing)

            Section {
                ForEach(lines, id: \.product.id) { line in
                    HStack {
                        Text("\(line.product.name) × \(line.quantity)").lineLimit(2)
                        Spacer()
                        Text(formatPrice(line.product.priceCents * line.quantity)).monospacedDigit()
                    }
                }
                summaryRow(t("tapMobile.shopCheckout.subtotal", default: "Subtotal"), cents: currentQuote?.subtotalCents ?? subtotalCents)
                if let quote = currentQuote {
                    if quote.taxInclusive {
                        summaryRow(t("tapMobile.shopCheckout.vatIncluded", default: "Includes VAT"), cents: quote.taxCents)
                            .foregroundStyle(.secondary)
                    } else {
                        summaryRow(t("tapMobile.shopCheckout.vat", default: "VAT"), cents: quote.taxCents)
                    }
                    summaryRow(t("tapMobile.shopCheckout.total", default: "Total"), cents: quote.totalCents)
                        .font(.headline)
                }
            } header: {
                Text(t("tapMobile.shopCheckout.summaryHeader", default: "Order summary"))
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if currentQuote == nil {
                        Text(t("tapMobile.shopCheckout.vatPending", default: "VAT is calculated from your delivery address."))
                    }
                    Text(t("tapMobile.shopCheckout.nonRefundable",
                           default: "Your hardware is custom-made with your branding and is non-refundable once production begins. Orders can be cancelled before production starts."))
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                Task { await continueToPayment() }
            } label: {
                if isPreparing {
                    ProgressView().tint(.white)
                } else if let quote = currentQuote {
                    Text("\(t("tapMobile.shopCheckout.payButton", default: "Pay")) \(formatPrice(quote.totalCents))")
                } else {
                    Text(t("tapMobile.shopCheckout.continueButton", default: "Continue to payment"))
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!address.isComplete || isPreparing)
            .padding(16)
            .background(.bar)
        }
    }

    private func summaryRow(_ label: String, cents: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(formatPrice(cents)).monospacedDigit()
        }
    }

    // MARK: Success

    private var successView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(t("tapMobile.shopCheckout.successTitle", default: "Order placed"))
                .font(.title2.bold())
            Text(t("tapMobile.shopCheckout.successBody",
                   default: "Thanks! We'll review your order and start production. It will appear in Orders in a moment."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            Button(t("tapMobile.shopCheckout.viewOrdersButton", default: "View orders"), action: onComplete)
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
    }

    // MARK: Actions

    /// Pre-fills the delivery address from the business's primary location.
    private func prefillAddress() async {
        guard !didPrefill else { return }
        didPrefill = true
        guard let response: LocationsResponse = try? await api.get("/api/locations"),
              let locations = response.locations,
              let location = locations.first(where: \.isCurrent) ?? locations.first,
              address == ShippingForm() // don't overwrite anything the user has typed
        else { return }
        address.name = location.name
        address.line1 = location.addressLine1 ?? ""
        address.line2 = location.addressLine2 ?? ""
        address.city = location.city ?? ""
        address.postcode = location.postcode ?? ""
    }

    private func continueToPayment() async {
        // Re-present the existing PaymentIntent if nothing changed (e.g. after cancelling the sheet).
        if currentQuote != nil, paymentSheet != nil {
            isPaymentSheetPresented = true
            return
        }

        isPreparing = true
        defer { isPreparing = false }

        let submitted = address
        let body = PaymentIntentBody(
            items: lines.compactMap { line in
                guard let key = line.product.lookupKey else { return nil }
                return .init(lookupKey: key, quantity: line.quantity)
            },
            shipping: .init(
                name: submitted.name.trimmed,
                line1: submitted.line1.trimmed,
                line2: submitted.line2.trimmed.nilIfBlank,
                city: submitted.city.trimmed,
                postcode: submitted.postcode.trimmed
            )
        )

        do {
            let response: PaymentQuote = try await api.post("/api/shop/payment-intent", body: body)
            paymentSheet = makePaymentSheet(for: response, address: submitted)
            quote = response
            quotedAddress = submitted
            isPaymentSheetPresented = true
        } catch let error as APIError where error.statusCode == 403
                    && (error.errorDescription ?? "").localizedCaseInsensitiveContains("subscription") {
            showSubscriptionRequired = true
        } catch is CancellationError {
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? t("tapMobile.shop.errorCheckoutBody")
        }
    }

    private func makePaymentSheet(for quote: PaymentQuote, address: ShippingForm) -> PaymentSheet {
        // Comes from the backend so test/live mode always matches the secret key that made the intent.
        STPAPIClient.shared.publishableKey = quote.publishableKey

        var configuration = PaymentSheet.Configuration()
        configuration.merchantDisplayName = "Linxwell"
        configuration.primaryButtonColor = UIColor(Theme.brandBlue)
        if let merchantId = Configuration.applePayMerchantID {
            configuration.applePay = .init(merchantId: merchantId, merchantCountryCode: "GB")
        }
        // Billing usually matches delivery; the sheet lets the user change it.
        configuration.defaultBillingDetails.name = address.name.trimmed
        configuration.defaultBillingDetails.address.line1 = address.line1.trimmed
        configuration.defaultBillingDetails.address.line2 = address.line2.trimmed.nilIfBlank
        configuration.defaultBillingDetails.address.city = address.city.trimmed
        configuration.defaultBillingDetails.address.postalCode = address.postcode.trimmed
        configuration.defaultBillingDetails.address.country = "GB"

        return PaymentSheet(paymentIntentClientSecret: quote.clientSecret, configuration: configuration)
    }

    private func handlePaymentResult(_ result: PaymentSheetResult) {
        switch result {
        case .completed:
            withAnimation { isComplete = true }
        case .canceled:
            break // Keep the quote so "Pay" re-opens the same PaymentIntent.
        case .failed(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func formatPrice(_ cents: Int) -> String {
        Formatting.currency(minorUnits: cents, code: quote?.currency ?? currency ?? "gbp")
    }
}
