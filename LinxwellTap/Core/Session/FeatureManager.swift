import Foundation
import Observation

/// Feature entitlement manager — mirrors useMobileFeatures() hook.
///
/// Design principles (from the RN hook):
/// - Backend is authoritative: features[] is the only access decision source
/// - Fail closed: hasFeature() returns false while loading, on error, or
///   when session context is missing
/// - No persistence: entitlement data lives only in memory
@Observable
final class FeatureManager {
    private(set) var features: [FeatureKey] = []
    private(set) var tier: SubscriptionTier?
    private(set) var subscriptionStatus: SubscriptionStatus?
    private(set) var addons: [String] = []
    private(set) var isTrialing = false
    private(set) var hasSubscription = false
    private(set) var isLoading = false
    private(set) var isError = false

    private var featureSet: Set<FeatureKey> = []

    /// Check if the tenant has a specific feature. Fail-closed: returns false while loading.
    func hasFeature(_ feature: FeatureKey) -> Bool {
        featureSet.contains(feature)
    }

    /// Fetch features from the backend.
    func load(api: APIClient) async {
        isLoading = true
        isError = false

        do {
            let response: TenantFeaturesResponse = try await api.get(APIRoutes.Tenant.features)
            features = response.features
            featureSet = Set(response.features)
            tier = response.tier
            subscriptionStatus = response.subscriptionStatus
            addons = response.addons
            isTrialing = response.isTrialing
            hasSubscription = response.hasSubscription
        } catch {
            isError = true
            // Fail closed — clear everything
            features = []
            featureSet = []
        }

        isLoading = false
    }

    /// Clear all state (e.g., on sign-out).
    func clear() {
        features = []
        featureSet = []
        tier = nil
        subscriptionStatus = nil
        addons = []
        isTrialing = false
        hasSubscription = false
    }
}
