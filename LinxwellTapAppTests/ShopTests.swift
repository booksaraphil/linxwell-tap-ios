import Foundation
import Testing
@testable import LinxwellTapApp

/// In the same suite as the loyalty tests: they share its stub, so must not run alongside them.
extension LoyaltyRequestTests {
    /// Shaped like the live shop's answer.
    nonisolated private static let catalogue = #"""
    {"products":[
     {"id":"p1","name":"Stand","description":"First.\r\n\r\n• Second","lookupKey":"tap_reception_stand","priceCents":2000,"currency":"gbp","imageUrl":"/tap/stand.png","variants":[
      {"id":"v1","name":"Acrylic — Clear","description":null,"priceCents":2000,"imageUrl":null,"lookupKey":"tap_stand_base_acrylic_clear","stockQuantity":27,"inStock":true},
      {"id":"v2","name":"Wood Flat — Natural","description":null,"priceCents":2500,"imageUrl":null,"lookupKey":"tap_stand_base_wood_flat_natural","stockQuantity":0,"inStock":false},
      {"id":"v3","name":"Wood Flat — Walnut","description":null,"priceCents":2500,"imageUrl":null,"lookupKey":"tap_stand_base_wood_flat_walnut","stockQuantity":3,"inStock":true}]},
     {"id":"p2","name":"Plaque","description":null,"lookupKey":"tap_station_plaque","priceCents":1000,"currency":"gbp","imageUrl":"/tap/plaque.png","variants":[]}]}
    """#

    private struct Catalogue: Decodable { let products: [ShopProduct] }

    private func products(_ json: String = catalogue) throws -> [ShopProduct] {
        try JSONDecoder().decode(Catalogue.self, from: Data(json.utf8)).products
    }

    private func emptyCart() -> (ShopCart, UserDefaults) {
        let defaults = UserDefaults(suiteName: "shop-tests")!
        defaults.removePersistentDomain(forName: "shop-tests")
        return (ShopCart(defaults: defaults), defaults)
    }

    private func delivery(_ country: String = "GB") -> ShopDeliveryDetails {
        ShopDeliveryDetails(email: " a@b.test ", name: "A B", line1: "1 Road", city: "Leeds", postcode: "LS1", country: country)
    }

    @Test func aStandIsSoldOnlyAsItsBase() throws {
        let (stand, plaque) = (try products()[0], try products()[1])
        let walnut = try #require(stand.cartLine(base: stand.bases[2]))
        #expect(walnut.lookupKey == "tap_stand_base_wood_flat_walnut")
        #expect(walnut.priceCents == 2500)
        #expect(stand.cartLine(base: nil) == nil)
        #expect(!stand.cartLines.contains { $0.lookupKey == "tap_reception_stand" })
        #expect(plaque.cartLines.map(\.lookupKey) == ["tap_station_plaque"])
        #expect(stand.styles.map(\.name) == ["Acrylic", "Wood Flat"])
        #expect(stand.styles[1].bases.map(\.finish) == ["Natural", "Walnut"])
        #expect(stand.photoURL == Configuration.tapWebURL + "/tap/stand.png")
    }

    @Test func cartKeepsToStockAndLimitsAndIsSaved() throws {
        let (cart, defaults) = emptyCart()
        let stand = try products()[0]
        let walnut = try #require(stand.cartLine(base: stand.bases[2]))
        for _ in 0..<5 { cart.add(walnut) }
        #expect(cart.count == 3)
        #expect(cart.subtotalCents == 7500)
        cart.add(try #require(stand.cartLine(base: stand.bases[1]))) // sold out
        #expect(cart.lines.count == 1)
        #expect(ShopCart(defaults: defaults).lines == cart.lines)
        cart.setQuantity(0, of: walnut.lookupKey)
        #expect(ShopCart(defaults: defaults).lines.isEmpty)
    }

    @Test func savedCartFollowsTheShop() throws {
        let (cart, _) = emptyCart()
        let shop = try products()
        cart.add(try #require(shop[0].cartLine(base: shop[0].bases[2])))
        cart.setQuantity(3, of: "tap_stand_base_wood_flat_walnut")
        cart.add(try #require(shop[1].cartLine(base: nil)))
        #expect(cart.canCheckOut)
        let changed = Self.catalogue.replacingOccurrences(of: #""stockQuantity":3"#, with: #""stockQuantity":1"#)
            .replacingOccurrences(of: "2500", with: "2600")
        cart.refresh(from: [try products(changed)[0]]) // the plaque is gone
        #expect(cart.lines.map(\.priceCents) == [2600])
        #expect(cart.lines.first?.quantity == 3)
        #expect(cart.lines.first?.problem != nil)
        #expect(!cart.canCheckOut)
    }

    @Test func deliveryIsPricedByCountry() {
        #expect(["GB", "IE", "CH", "US"].map(ShopDelivery.cents) == [0, 799, 799, 1299])
        #expect(ShopDelivery.code(named: "United Kingdom") == "GB")
        #expect(ShopDelivery.code(named: "uk") == "GB")
        #expect(ShopDelivery.code(named: "Ireland") == "IE")
        #expect(ShopDelivery.code(named: "Narnia") == nil)
        let all = ShopDelivery.commonCountries + ShopDelivery.sortedOtherCountries
        #expect(Set(all).count == all.count)
    }

    @Test func checkoutSendsWhatTheServerReads() throws {
        let line = try #require(try products()[1].cartLine(base: nil))
        let data = try JSONEncoder().encode(delivery("IE").body(for: [line]))
        let sent = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect(sent == [
            "items": [["lookupKey": "tap_station_plaque", "quantity": 1]],
            "shipping": ["email": "a@b.test", "name": "A B", "line1": "1 Road", "city": "Leeds", "postcode": "LS1", "country": "IE"],
        ] as NSDictionary)
    }

    @Test func aPaymentIsReusedUntilTheOrderChanges() async throws {
        reply { _ in (200, #"{"clientSecret":"pi_1_secret_2"}"#) }
        let line = try #require(try products()[1].cartLine(base: nil))
        let checkout = ShopCheckout(api: api)
        checkout.details = delivery()
        try await checkout.prepare([line])
        try await checkout.prepare([line])
        #expect(sent.map(\.path) == ["/api/shop/checkout"])
        #expect(checkout.paymentSheet != nil)
        checkout.details.country = "US"
        try await checkout.prepare([line])
        #expect(sent.count == 2)
        #expect(checkout.totalCents(subtotal: 1000) == 2299)
    }

    @Test func aPromoCodeChangesTheTotalAndTheSheet() async throws {
        reply {
            $0.path == "/api/shop/promo"
                ? (200, #"{"discountCents":200,"discountLabel":"20% off","promoCode":"TAP20","newTotalCents":800}"#)
                : (200, #"{"clientSecret":"pi_1_secret_2"}"#)
        }
        let checkout = ShopCheckout(api: api)
        checkout.details = delivery()
        try await checkout.prepare([try #require(try products()[1].cartLine(base: nil))])
        let before = checkout.paymentSheet
        try await checkout.apply(code: " tap20 ")
        #expect(sent.last?.body == ["code": "tap20", "paymentIntentId": "pi_1"])
        #expect(checkout.totalCents(subtotal: 1000) == 800)
        #expect(checkout.paymentSheet !== before)
        #expect(checkout.clientSecret == "pi_1_secret_2")
        try await checkout.removeDiscount()
        #expect(checkout.totalCents(subtotal: 1000) == 1000)
    }

    @Test func aRefusedOrderShowsTheServersReasonAndCannotBePaid() async throws {
        reply { _ in (400, #"{"error":"Only 1 left for wood flat walnut."}"#) }
        let checkout = ShopCheckout(api: api)
        checkout.details = delivery()
        let line = try #require(try products()[1].cartLine(base: nil))
        await #expect { try await checkout.prepare([line]) } throws: { $0.localizedDescription == "Only 1 left for wood flat walnut." }
        #expect(checkout.paymentSheet == nil)
    }

    @Test func theFormStartsFromTheAccountButKeepsWhatWasTyped() async {
        LoyaltyStub.reset { _ in
            (200, #"{"locations":[{"id":"loc-2","name":"Main","businessName":"Cafe","address":{"line1":"1 High St","line2":null,"city":"Cork","postcode":"T12","country":"Ireland"}}]}"#)
        }
        let checkout = ShopCheckout(api: api)
        await checkout.prefill(email: "a@b.test", name: "A B")
        #expect(checkout.details == ShopDeliveryDetails(email: "a@b.test", name: "A B", line1: "1 High St", city: "Cork",
                                                        postcode: "T12", country: "IE", companyName: "Cafe"))
        let typed = ShopCheckout(api: api)
        typed.details.line1 = "2 Low St"
        typed.details.email = "c@d.test"
        await typed.prefill(email: "a@b.test", name: "A B")
        #expect(typed.details.line1 == "2 Low St")
        #expect(typed.details.email == "c@d.test")
        #expect(typed.details.city.isEmpty)
    }

    @Test func paymentsAreSetUpInTheApp() {
        #expect(Configuration.stripePublishableKey.hasPrefix("pk_"))
        let types = Bundle.main.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        #expect(schemes.contains { Configuration.stripeReturnURL.hasPrefix($0 + "://") })
    }
}
