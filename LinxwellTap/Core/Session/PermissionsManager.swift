import Foundation
import Observation

/// Permission resolution — mirrors usePermissions() hook.
///
/// Owners: all permissions granted (bypass).
/// Staff: reads access_level from staff table, maps to preset permissions.
/// Custom: uses custom_permissions from staff record.
@Observable
final class PermissionsManager {
    private(set) var accessLevel: String = "basic"
    private(set) var staffId: String?
    private(set) var isLoading = true

    private var permissions: Set<Permission> = []
    private var isOwner = false

    /// Check if the current user has a specific permission.
    func can(_ permission: Permission) -> Bool {
        if isOwner { return true }
        return permissions.contains(permission)
    }

    /// Load permissions for the current session.
    /// Owners bypass — staff permissions are fetched from Supabase.
    func load(session: SessionStore, supabase: SupabaseClient?) async {
        isLoading = true
        defer { isLoading = false }

        guard let role = session.role else { return }

        if role == .owner {
            isOwner = true
            accessLevel = "owner"
            permissions = AccessLevelPreset.owner
            return
        }

        // For staff: fetch from Supabase
        // TODO: Wire up actual Supabase query once SDK is integrated
        // let result = try await supabase.from("staff")
        //     .select("id, access_level, custom_permissions")
        //     .eq("clerk_user_id", clerkUserId)
        //     .single()
        //
        // if result.accessLevel == "custom" {
        //     permissions = parseCustomPermissions(result.customPermissions)
        // } else {
        //     permissions = AccessLevelPreset.preset(for: result.accessLevel)
        // }

        isOwner = false
        accessLevel = "basic"
        permissions = AccessLevelPreset.basic
    }
}

/// Placeholder — replace with actual Supabase Swift client type
typealias SupabaseClient = AnyObject
