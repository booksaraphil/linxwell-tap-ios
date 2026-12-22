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

    /// Returns the stored scanner token, pairing this phone first if needed. A token paired
    /// by another user is never used: its scans would count for that user's business.
    func scannerDeviceToken() async throws -> String {
        if let userId = session.userId,
           KeychainManager.get(KeychainManager.scannerDeviceUserKey) == userId,
           let stored = KeychainManager.get(KeychainManager.scannerDeviceTokenKey) { return stored }
        return try await pairThisPhone()
    }

    /// Pairs the phone as a scanner and stores the new token with the user it belongs to.
    @discardableResult
    func pairThisPhone() async throws -> String {
        let userId = session.userId
        let response: MobilePairResponse = try await post(APIRoutes.Scanner.mobilePair)
        KeychainManager.delete(KeychainManager.scannerDeviceUserKey)
        if let userId, userId == session.userId,
           KeychainManager.set(KeychainManager.scannerDeviceTokenKey, value: response.deviceToken) {
            KeychainManager.set(KeychainManager.scannerDeviceUserKey, value: userId)
        }
        return response.deviceToken
    }

    /// Runs `call` with this phone's token. If the phone was removed as a scanner since,
    /// the server answers 401: pair again and retry once.
    private func withScannerToken<T>(_ call: (String) async throws -> T) async throws -> T {
        do {
            return try await call(try await scannerDeviceToken())
        } catch let error as APIError where error.statusCode == 401 {
            return try await call(try await pairThisPhone())
        }
    }

    func scanLoyaltyCard(_ code: String) async throws -> ScanResult {
        try await withScannerToken { try await post(APIRoutes.Scanner.scan, body: ScanBody(deviceToken: $0, code: code)) }
    }

    /// Awards a stamp and returns the new visit count.
    func awardStamp(publicId: String) async throws -> Int {
        let response: AwardResponse = try await withScannerToken {
            try await post(APIRoutes.Scanner.award, body: AwardBody(deviceToken: $0, publicId: publicId))
        }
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
