import Foundation

/// Scanner API — ports `use-tap-scanner.ts`.
///
/// Every scan/award call carries a per-phone `deviceToken`, obtained once from
/// `/api/scanner/mobile-pair` and kept in the Keychain.
extension APIClient {
    private struct MobilePairResponse: Decodable { let deviceToken: String }
    private struct ScanBody: Encodable { let deviceToken: String; let code: String }
    private struct AwardBody: Encodable { let deviceToken: String; let publicId: String }
    private struct AwardResponse: Decodable { let visitCount: Int }

    /// Returns the stored scanner device token, pairing this phone first if needed.
    func scannerDeviceToken() async throws -> String {
        if let stored = KeychainManager.get(KeychainManager.scannerDeviceTokenKey) { return stored }
        return try await pairThisPhone()
    }

    /// Pairs the phone as a scanner and stores the new token.
    @discardableResult
    func pairThisPhone() async throws -> String {
        let response: MobilePairResponse = try await post(APIRoutes.Scanner.mobilePair)
        _ = KeychainManager.set(KeychainManager.scannerDeviceTokenKey, value: response.deviceToken)
        return response.deviceToken
    }

    func scanLoyaltyCard(_ code: String) async throws -> ScanResult {
        try await post(APIRoutes.Scanner.scan, body: ScanBody(deviceToken: try await scannerDeviceToken(), code: code))
    }

    /// Awards a stamp and returns the new visit count.
    func awardStamp(publicId: String) async throws -> Int {
        let response: AwardResponse = try await post(
            APIRoutes.Scanner.award, body: AwardBody(deviceToken: try await scannerDeviceToken(), publicId: publicId)
        )
        return response.visitCount
    }
}

/// Validates a loyalty-pass QR code: `https://…/l/c/<32 hex chars>`.
func loyaltyPublicId(fromQRCode raw: String) -> String? {
    guard let url = URL(string: raw.trimmed) else { return nil }
    let segments = url.path.split(separator: "/").map(String.init)
    guard segments.count == 3, segments[0] == "l", segments[1] == "c",
          segments[2].range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else { return nil }
    return segments[2]
}
