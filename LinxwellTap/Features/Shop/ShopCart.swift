import Foundation
import Observation

/// Something in the cart. A stand is sold as its base, so `lookupKey` is then the base's key and
/// its price is the whole stand's. Prices are for display: the server sets the real ones.
struct ShopCartLine: Codable, Identifiable, Hashable {
    let lookupKey: String
    var name: String
    var option: String?
    var priceCents: Int
    var imageUrl: String?
    /// Nil when stock isn't tracked.
    var stock: Int?
    var quantity = 1

    var id: String { lookupKey }
    var totalCents: Int { priceCents * quantity }
    var maxQuantity: Int { min(stock ?? ShopCart.maxQuantity, ShopCart.maxQuantity) }

    /// Why this can't be bought as it is.
    var problem: String? {
        guard quantity > maxQuantity else { return nil }
        return maxQuantity <= 0
            ? t("tapMobile.shop.soldOut", default: "Sold out")
            : t("tapMobile.shop.onlyLeft", default: "Only {count} left").replacingOccurrences(of: "{count}", with: "\(maxQuantity)")
    }
}

/// The shop's cart, kept on the phone.
@Observable
@MainActor
final class ShopCart {
    /// The server's limits.
    nonisolated static let maxQuantity = 20
    nonisolated static let maxLines = 10
    nonisolated private static let key = "shop.cart"

    private(set) var lines: [ShopCartLine] {
        didSet { defaults.set(try? JSONEncoder().encode(lines), forKey: Self.key) }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lines = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([ShopCartLine].self, from: $0) } ?? []
    }

    var count: Int { lines.reduce(0) { $0 + $1.quantity } }
    var subtotalCents: Int { lines.reduce(0) { $0 + $1.totalCents } }
    var canCheckOut: Bool { !lines.isEmpty && lines.allSatisfy { $0.problem == nil } }

    func quantity(of lookupKey: String?) -> Int { lines.first { $0.lookupKey == lookupKey }?.quantity ?? 0 }

    func canAdd(_ line: ShopCartLine) -> Bool {
        quantity(of: line.lookupKey) < line.maxQuantity
            && (lines.count < Self.maxLines || lines.contains { $0.lookupKey == line.lookupKey })
    }

    func add(_ line: ShopCartLine) {
        guard canAdd(line) else { return }
        if let index = lines.firstIndex(where: { $0.lookupKey == line.lookupKey }) {
            lines[index].quantity += 1
        } else {
            lines.append(line)
        }
    }

    /// Zero removes it.
    func setQuantity(_ quantity: Int, of lookupKey: String) {
        guard let index = lines.firstIndex(where: { $0.lookupKey == lookupKey }) else { return }
        if quantity <= 0 {
            lines.remove(at: index)
        } else {
            lines[index].quantity = min(quantity, Self.maxQuantity)
        }
    }

    func clear() { lines = [] }

    /// Brings saved lines up to date with the shop, and drops anything no longer sold.
    func refresh(from products: [ShopProduct]) {
        let onSale = Dictionary(products.flatMap(\.cartLines).map { ($0.lookupKey, $0) }, uniquingKeysWith: { first, _ in first })
        lines = lines.compactMap { old in
            guard var line = onSale[old.lookupKey] else { return nil }
            line.quantity = old.quantity
            return line
        }
    }
}
