import Foundation
import Observation
import StripePaymentSheet
import SwiftUI

/// Body of `POST /api/shop/checkout`.
struct ShopCheckoutBody: Encodable, Equatable {
    struct Item: Encodable, Equatable { let lookupKey: String; let quantity: Int }
    struct Shipping: Encodable, Equatable {
        let email: String
        let name: String
        let line1: String
        let line2: String?
        let city: String
        let postcode: String
        /// Two letters, such as "GB".
        let country: String
        let companyName: String?
        let vatNumber: String?
        let poNumber: String?
    }
    let items: [Item]
    let shipping: Shipping
}

/// The delivery form.
struct ShopDeliveryDetails: Equatable {
    var email = ""
    var name = ""
    var line1 = ""
    var line2 = ""
    var city = ""
    var postcode = ""
    var country = "GB"
    var companyName = ""
    var vatNumber = ""
    var poNumber = ""

    var isComplete: Bool {
        email.contains("@") && [name, line1, city, postcode].allSatisfy { !$0.trimmed.isEmpty }
    }

    /// For the review screen.
    var summary: String {
        [name, companyName, line1, line2, "\(city.trimmed) \(postcode.trimmed)", ShopDelivery.name(country), email]
            .compactMap(\.nilIfBlank).joined(separator: "\n")
    }

    func body(for lines: [ShopCartLine]) -> ShopCheckoutBody {
        ShopCheckoutBody(
            items: lines.map { .init(lookupKey: $0.lookupKey, quantity: $0.quantity) },
            shipping: .init(email: email.trimmed, name: name.trimmed, line1: line1.trimmed, line2: line2.nilIfBlank,
                            city: city.trimmed, postcode: postcode.trimmed, country: country,
                            companyName: companyName.nilIfBlank, vatNumber: vatNumber.nilIfBlank, poNumber: poNumber.nilIfBlank)
        )
    }
}

struct ShopDiscount: Decodable, Equatable {
    let discountCents: Int
    let discountLabel: String
    let promoCode: String
}

/// One checkout. The server prices the order; its Stripe webhook creates it once paid, so the app
/// never does.
@Observable
@MainActor
final class ShopCheckout {
    var details = ShopDeliveryDetails()
    private(set) var discount: ShopDiscount?
    /// Ready before Pay is tapped: Stripe ignores a sheet that is attached and opened at once.
    private(set) var paymentSheet: PaymentSheet?
    private(set) var isWorking = false
    private(set) var isPaid = false

    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private(set) var clientSecret: String?
    /// What `clientSecret` was made for.
    @ObservationIgnored private var paymentBody: ShopCheckoutBody?

    init(api: APIClient) {
        self.api = api
    }

    private struct PaymentResponse: Decodable { let clientSecret: String }
    private struct PromoBody: Encodable { let code: String; let paymentIntentId: String }

    func totalCents(subtotal: Int) -> Int {
        // 50p is the least Stripe can take.
        max(subtotal - (discount?.discountCents ?? 0) + ShopDelivery.cents(details.country), 50)
    }

    /// Fills the form from the account and the location in use. Never replaces what was typed.
    func prefill(email: String, name: String) async {
        if details.email.isEmpty { details.email = email }
        if details.name.isEmpty { details.name = name }
        guard let locations = try? await api.fetchLocations(),
              let location = locations.first(where: { $0.id == api.session.currentLocationId }) ?? locations.first
        else { return }
        if details.companyName.isEmpty { details.companyName = location.businessName?.nilIfBlank ?? location.name }
        guard let address = location.address,
              [details.line1, details.line2, details.city, details.postcode].allSatisfy(\.isEmpty), details.country == "GB"
        else { return }
        details.line1 = address.line1 ?? ""
        details.line2 = address.line2 ?? ""
        details.city = address.city ?? ""
        details.postcode = address.postcode ?? ""
        details.country = ShopDelivery.code(named: address.country) ?? "GB"
    }

    /// Asks for a payment, unless nothing changed since the last one.
    func prepare(_ lines: [ShopCartLine]) async throws {
        let body = details.body(for: lines)
        if clientSecret != nil, body == paymentBody { return }
        isWorking = true
        defer { isWorking = false }
        clientSecret = nil
        paymentSheet = nil
        discount = nil
        let response: PaymentResponse = try await api.post(APIRoutes.Shop.checkout, body: body)
        clientSecret = response.clientSecret
        paymentBody = body
        makePaymentSheet()
    }

    func apply(code: String) async throws {
        guard let paymentIntentId else { return }
        isWorking = true
        defer { isWorking = false }
        discount = try await api.post(APIRoutes.Shop.promo, body: PromoBody(code: code.trimmed, paymentIntentId: paymentIntentId))
        makePaymentSheet()
    }

    func removeDiscount() async throws {
        guard let paymentIntentId else { return }
        isWorking = true
        defer { isWorking = false }
        try await api.send(APIRoutes.Shop.promo, method: .post, body: PromoBody(code: "__REMOVE__", paymentIntentId: paymentIntentId))
        discount = nil
        makePaymentSheet()
    }

    func markPaid() {
        isPaid = true
        clientSecret = nil
        paymentBody = nil
    }

    /// The part of the secret before `_secret_`.
    private var paymentIntentId: String? { clientSecret?.components(separatedBy: "_secret_").first }

    /// Also needed after a promo code: an older sheet can show the old amount.
    private func makePaymentSheet() {
        guard let clientSecret, let shipping = paymentBody?.shipping else { return }
        STPAPIClient.shared.publishableKey = Configuration.stripePublishableKey

        var configuration = PaymentSheet.Configuration()
        configuration.merchantDisplayName = "Linxwell"
        configuration.primaryButtonColor = UIColor(Theme.brandBlue)
        configuration.returnURL = Configuration.stripeReturnURL
        if let merchantId = Configuration.applePayMerchantID {
            configuration.applePay = .init(merchantId: merchantId, merchantCountryCode: "GB")
        }
        // Billing usually matches delivery; the sheet lets the user change it.
        configuration.defaultBillingDetails.name = shipping.name
        configuration.defaultBillingDetails.email = shipping.email
        configuration.defaultBillingDetails.address = .init(
            city: shipping.city, country: shipping.country, line1: shipping.line1,
            line2: shipping.line2, postalCode: shipping.postcode
        )
        paymentSheet = PaymentSheet(paymentIntentClientSecret: clientSecret, configuration: configuration)
    }
}
