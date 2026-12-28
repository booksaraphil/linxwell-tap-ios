import Foundation

/// Scanner API — ports `use-tap-scanner.ts`.
///
/// Every scan/award call carries a per-phone `deviceToken`, obtained once from
/// `/api/scanner/mobile-pair` and kept in the Keychain.
extension APIClient {
    private struct MobilePairResponse: Decodable { let deviceToken: String }
    private struct ScanBody: Encodable { let deviceToken: String; let code: String }
    private struct AwardBody: Encodable { let deviceToken: String; let publicId: String }
    private struct RedeemBody: Encodable { let deviceToken: String; let publicId: String; let rewardDefinitionId: String; let requestId: String }
    private struct RedeemRefusal: Decodable { let error: String }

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

    /// Adds a stamp. The route can't tell a repeat: after a lost answer scan the card again and look, never send
    /// it again by itself.
    func awardStamp(publicId: String) async throws {
        try await withScannerToken {
            try await send(APIRoutes.Scanner.award, method: .post, body: AwardBody(deviceToken: $0, publicId: publicId))
        }
    }

    /// Uses one of a scanned customer's rewards; it can't be undone. Keep `requestId` when trying again after a
    /// lost answer: the server uses one reward for each.
    func redeemScannedReward(_ rewardId: String, publicId: String, requestId: String) async throws -> LoyaltyRedeemResult {
        do {
            try await withScannerToken {
                try await send(APIRoutes.Scanner.redeem, method: .post,
                               body: RedeemBody(deviceToken: $0, publicId: publicId, rewardDefinitionId: rewardId, requestId: requestId))
            }
            return .used
        } catch let error as APIError where error.statusCode == 422 {
            switch error.details(RedeemRefusal.self)?.error {
            case "none_available": return .noneReady
            case "reward_not_found": return .removed
            default: throw error
            }
        }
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
