import SwiftUI

/// Typography system using SF Pro (iOS system font).
///
/// SF Pro supports every script iOS supports — Latin, Arabic, Bengali,
/// CJK (Chinese, Japanese, Korean), Cyrillic, Greek, Devanagari, Thai,
/// Vietnamese, and more. It also handles RTL layout automatically.
///
/// This replaces Satoshi (Latin-only) from the React Native app.
/// No font files or Info.plist registration needed.
extension Font {
    /// App typography — maps to SF Pro with the rounded design for friendliness.
    static func app(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    // Semantic aliases
    static let appTitle = Font.system(size: 28, weight: .bold, design: .rounded)
    static let appHeadline = Font.system(size: 20, weight: .semibold, design: .rounded)
    static let appSubheadline = Font.system(size: 16, weight: .medium, design: .rounded)
    static let appBody = Font.system(size: 15, weight: .regular, design: .rounded)
    static let appCaption = Font.system(size: 13, weight: .regular, design: .rounded)
    static let appSmall = Font.system(size: 11, weight: .medium, design: .rounded)
}
