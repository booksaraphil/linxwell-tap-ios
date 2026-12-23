import Foundation

/// Delivery prices, copied from the website's `tap/shipping.ts` for display. The server works out
/// what is charged from the country.
enum ShopDelivery {
    enum Zone { case uk, europe, world }

    private static let europe = Set("""
        AT BE BG HR CY CZ DK EE FI FR DE GR HU IE IT LV LT LU MT NL PL PT RO SK SI ES SE \
        NO CH IS LI AL AD BA GI MC ME MK RS SM VA
        """.split(separator: " ").map(String.init))

    static func zone(_ country: String) -> Zone {
        country == "GB" ? .uk : europe.contains(country) ? .europe : .world
    }

    static func cents(_ country: String) -> Int {
        switch zone(country) {
        case .uk: 0
        case .europe: 799
        case .world: 1299
        }
    }

    /// Listed first in the picker.
    static let commonCountries = "GB US CA AU IE FR DE NL ES IT PT SE NO DK BE CH AT PL CZ FI"
        .split(separator: " ").map(String.init)

    private static let otherCountries = """
        AF AL DZ AD AO AG AR AM AZ BS BH BD BB BY BZ BJ BT BO BA BW BR BN BG BF BI KH CM CV CF TD CL CN CO KM CG CR \
        HR CU CY CD DJ DM DO EC EG SV GQ ER EE SZ ET FJ GA GM GE GH GR GD GT GN GW GY HT HN HK HU IS IN ID IR IQ IL \
        JM JP JO KZ KE KI KW KG LA LV LB LS LR LY LI LT LU MG MW MY MV ML MT MH MR MU MX FM MD MC MN ME MA MZ MM NA \
        NR NP NZ NI NE NG KP MK OM PK PW PS PA PG PY PE PH QA RO RU RW KN LC VC WS SM ST SA SN RS SC SL SG SK SI SB \
        SO ZA KR SS LK SD SR SY TW TJ TZ TH TL TG TO TT TN TR TM TV UG UA AE UY UZ VU VA VE VN YE ZM ZW
        """.split(separator: " ").map(String.init)

    static let sortedOtherCountries = otherCountries
        .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }

    static func name(_ country: String) -> String {
        Locale.current.localizedString(forRegionCode: country) ?? country
    }

    /// Locations store their country as English text, such as "United Kingdom".
    static func code(named text: String?) -> String? {
        guard let text = text?.nilIfBlank else { return nil }
        if text.uppercased() == "UK" { return "GB" }
        let english = Locale(identifier: "en_GB")
        return (commonCountries + otherCountries).first {
            $0 == text.uppercased()
                || english.localizedString(forRegionCode: $0)?.caseInsensitiveCompare(text) == .orderedSame
        }
    }
}
