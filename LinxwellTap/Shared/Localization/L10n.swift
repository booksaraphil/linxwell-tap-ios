import Foundation

/// Translates a key from `Localizable.strings` — mirrors the RN `t()` function.
///
/// Keys are the same dotted keys used by the React Native app
/// (e.g. `tapMobile.feedback.title`). The `.lproj` files are generated from
/// `src/lib/i18n/locales/*.json` by `scripts/generate_localizations.py`.
///
/// Supports:
/// 1. i18next plural suffixes: with a `count` param, `key_one` / `key_few` /
///    `key_other` … are chosen by the current language's plural rules
/// 2. ICU plural blocks: `{count, plural, one {# item} other {# items}}`
/// 3. `{{param}}` interpolation
///
/// Missing keys fall back to the English value, then to the key itself.
func t(_ key: String, _ params: [String: CustomStringConvertible] = [:]) -> String {
    var value = L10n.lookup(key)
    if value == key, let count = params["count"].flatMap({ Double($0.description) }) {
        value = L10n.lookupPlural(key, count: count)
    }
    if !params.isEmpty {
        if value.contains(", plural,") {
            value = L10n.resolvePlurals(value, params: params)
        }
        for (name, param) in params {
            value = value.replacingOccurrences(of: "{{\(name)}}", with: param.description)
        }
    }
    return value
}

/// Like `t`, but returns `fallback` when the key has no translation.
func t(_ key: String, default fallback: String, _ params: [String: CustomStringConvertible] = [:]) -> String {
    let value = L10n.lookup(key)
    return params.reduce(value == key ? fallback : value) {
        $0.replacingOccurrences(of: "{{\($1.key)}}", with: $1.value.description)
    }
}

enum L10n {
    private static let missing = "\u{0}__missing__"

    /// English bundle used as a fallback when the current locale lacks a key.
    private static let englishBundle: Bundle? = {
        guard let path = Bundle.main.path(forResource: "en", ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }()

    static func lookup(_ key: String) -> String {
        if let corrected = correctedTexts[key] { return corrected }
        let value = Bundle.main.localizedString(forKey: key, value: missing, table: nil)
        if value != missing { return value }
        if let english = englishBundle?.localizedString(forKey: key, value: missing, table: nil),
           english != missing {
            return english
        }
        return key
    }

    /// Minimal ICU plural resolver (one/other, plus zero/few/many when present).
    static func resolvePlurals(_ template: String, params: [String: CustomStringConvertible]) -> String {
        let pattern = #"\{(\w+),\s*plural,\s*((?:[a-z]+\s*\{[^}]*\}\s*)+)\}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return template }
        let formRegex = try? NSRegularExpression(pattern: #"([a-z]+)\s*\{([^}]*)\}"#)

        // Replace back-to-front using NSRange so earlier ranges stay valid.
        let result = NSMutableString(string: template)
        let matches = regex.matches(in: template, range: NSRange(template.startIndex..., in: template))
        for match in matches.reversed() {
            guard let nameRange = Range(match.range(at: 1), in: template),
                  let formsRange = Range(match.range(at: 2), in: template),
                  let raw = params[String(template[nameRange])],
                  let count = Double(raw.description) else { continue }

            let formsString = String(template[formsRange])
            var forms: [String: String] = [:]
            formRegex?.matches(in: formsString, range: NSRange(formsString.startIndex..., in: formsString)).forEach {
                if let k = Range($0.range(at: 1), in: formsString), let v = Range($0.range(at: 2), in: formsString) {
                    forms[String(formsString[k])] = String(formsString[v])
                }
            }
            let selected = forms[pluralCategory(for: count)] ?? forms["other"] ?? ""
            let countText = count.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(count)) : String(count)
            result.replaceCharacters(in: match.range, with: selected.replacingOccurrences(of: "#", with: countText))
        }
        return result as String
    }

    // MARK: - Plural suffixes (i18next style: key_one, key_few, key_other …)

    /// Looks up `key_<category>`, falling back to `key_other`, then the bare key.
    static func lookupPlural(_ key: String, count: Double) -> String {
        for suffix in [pluralCategory(for: count), "other"] {
            let value = lookup("\(key)_\(suffix)")
            if value != "\(key)_\(suffix)" { return value }
        }
        return key
    }

    /// Language the bundle actually resolved to (e.g. "pl", "zh-Hans", "de-CH").
    private static var language: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return String(code.prefix { $0 != "-" && $0 != "_" })
    }

    /// CLDR cardinal plural category for integer counts in the supported languages.
    /// Non-integers use "other" (sufficient for item counts).
    static func pluralCategory(for count: Double, language: String = L10n.language) -> String {
        guard count >= 0, count.rounded() == count, count < Double(Int.max) else { return "other" }
        let n = Int(count)
        let mod10 = n % 10, mod100 = n % 100
        switch language {
        case "ja", "ko", "zh", "vi":
            return "other"
        case "fr", "pt", "bn":
            return n <= 1 ? "one" : (language == "fr" && n != 0 && n % 1_000_000 == 0 ? "many" : "other")
        case "ru":
            if mod10 == 1 && mod100 != 11 { return "one" }
            if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "few" }
            return "many"
        case "pl":
            if n == 1 { return "one" }
            if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "few" }
            return "many"
        case "lt":
            if mod10 == 1 && !(11...19).contains(mod100) { return "one" }
            if (2...9).contains(mod10) && !(11...19).contains(mod100) { return "few" }
            return "other"
        case "lv":
            if mod10 == 0 || (11...19).contains(mod100) { return "zero" }
            if mod10 == 1 && mod100 != 11 { return "one" }
            return "other"
        case "ar":
            switch n {
            case 0: return "zero"
            case 1: return "one"
            case 2: return "two"
            default:
                if (3...10).contains(mod100) { return "few" }
                if (11...99).contains(mod100) { return "many" }
                return "other"
            }
        case "es", "it":
            return n == 1 ? "one" : (n != 0 && n % 1_000_000 == 0 ? "many" : "other")
        default: // en, de, da, el, et, fi, nl, tr
            return n == 1 ? "one" : "other"
        }
    }
}
