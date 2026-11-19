import SwiftUI
import UIKit

/// Design tokens matching the React Native app.
enum Theme {
    // Brand colours
    static let brandBlue = Color(hex: 0x2979FC)
    static let tabInactive = Color(hex: 0x8E8E93)
    /// Onboarding accent (welcome / get-started CTAs).
    static let onboardingOrange = Color(hex: 0xD4511E)
    /// Analytics accent used on loyalty stat cards.
    static let loyaltyAccent = Color(hex: 0xE8672C)

    // Backgrounds (system-adaptive)
    static let backgroundPrimary = Color(uiColor: .systemGroupedBackground)
    static let backgroundSecondary = Color(uiColor: .secondarySystemGroupedBackground)

    // Text
    static let textPrimary = Color(uiColor: .label)
    static let textSecondary = Color(uiColor: .secondaryLabel)
}

extension Color {
    init(hex: UInt, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// Parses "#RRGGBB" / "RRGGBB". Returns nil for invalid input.
    init?(hexString: String?) {
        guard var value = hexString?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt(value, radix: 16) else { return nil }
        self.init(hex: number)
    }

    /// "#RRGGBB" representation (sRGB).
    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func clamp(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", clamp(r), clamp(g), clamp(b))
    }

    /// Whether white text is more legible than black on this colour.
    var prefersLightForeground: Bool {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        return luminance < 0.6
    }
}
