import Foundation
import Observation

// MARK: - Models (ports use-page-config.ts)

struct PageConfigAction: Codable, Identifiable, Hashable {
    var id: String
    var actionType: String
    var label: String
    var url: String?
    var sortOrder: Int
    var isEnabled: Bool
    var icon: String?
    var metadata: JSONValue?
}

struct PageConfigBranding: Codable, Hashable {
    var name: String?
    var logoUrl: String?
    var coverUrl: String?
    var brandColor: String?
    var tagline: String?
    var backgroundStyle: String?
    var buttonTint: String?
}

struct PageConfigData: Codable {
    var actions: [PageConfigAction]
    var branding: PageConfigBranding?
    var primaryActionId: String?
    var settings: JSONValue?
}

struct MappedExperience: Codable {
    var id: String
    var name: String
    var isActive: Bool?
    var assignedDeviceCount: Int?
    var brandColor: String?
    var tagline: String?
    var title: String?
    var logoUrl: String?
    var coverUrl: String?
    var backgroundStyle: String?
    var buttonTint: String?
    var settings: JSONValue?
    var actions: [PageConfigAction]?
}

struct PageConfigResponse: Codable {
    var config: PageConfigData
    var experience: MappedExperience
}

/// Action as sent on update (`id` omitted for new actions).
struct PageConfigActionUpdate: Encodable {
    var id: String?
    var actionType: String
    var label: String
    var url: String?
    var sortOrder: Int
    var isEnabled: Bool
    /// The server clears an existing icon when this is left out.
    var icon: String?
    var metadata: JSONValue?
    /// The server only removes an action when told to; leaving it out keeps it.
    var delete: Bool?

    enum CodingKeys: String, CodingKey {
        case id, actionType, label, url, sortOrder, isEnabled, icon, metadata, delete = "_delete"
    }

    init(id: String?, actionType: String, label: String, url: String?, sortOrder: Int, isEnabled: Bool, icon: String? = nil, metadata: JSONValue?) {
        self.id = (id?.isEmpty ?? true) ? nil : id
        self.actionType = actionType
        self.label = label
        self.url = url
        self.sortOrder = sortOrder
        self.isEnabled = isEnabled
        self.icon = icon
        self.metadata = metadata
    }

    init(_ action: PageConfigAction, metadata: JSONValue? = nil, isEnabled: Bool? = nil) {
        id = action.id.isEmpty ? nil : action.id
        actionType = action.actionType
        label = action.label
        url = action.url
        sortOrder = action.sortOrder
        self.isEnabled = isEnabled ?? action.isEnabled
        icon = action.icon
        self.metadata = metadata ?? action.metadata
    }

    /// Whether the page read back after saving has this action as it was sent.
    func isKept(in saved: [PageConfigAction]) -> Bool {
        saved.contains {
            (id == nil || $0.id == id) && $0.actionType == actionType && $0.label == label && $0.sortOrder == sortOrder
                && $0.isEnabled == isEnabled && $0.url?.nilIfBlank == url?.nilIfBlank
        }
    }

    /// `updates` plus a deletion for each of `current` they leave out.
    static func deletingMissing(_ updates: [PageConfigActionUpdate], from current: [PageConfigAction]) -> [PageConfigActionUpdate] {
        let kept = Set(updates.compactMap(\.id))
        return updates + current.filter { !$0.id.isEmpty && !kept.contains($0.id) }.map {
            var update = PageConfigActionUpdate($0)
            update.delete = true
            return update
        }
    }
}

/// Update payload — only non-nil fields are sent.
struct PageConfigUpdate: Encodable {
    var actions: [PageConfigActionUpdate]?
    var name: String?
    var brandColor: String?
    var tagline: String?
    var logoUrl: String?
    var coverUrl: String?
    var backgroundStyle: String?
    var buttonTint: String?
    var primaryActionId: String?
    var settings: JSONValue?
}

/// Branding PUT body — nil optionals encode as `null` to clear the field.
struct BrandingSave: Encodable {
    var brandColor: String?
    var tagline: String?
    var title: String?
    var logoUrl: String?
    var coverUrl: String?
    var backgroundStyle: String
    var buttonTint: String
    /// The complete set of actions. Only sent when their order changed.
    var actions: [PageConfigActionUpdate]?
    var primaryActionId: String?

    enum CodingKeys: String, CodingKey {
        case brandColor, tagline, title, logoUrl, coverUrl, backgroundStyle, buttonTint, actions, primaryActionId
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(brandColor, forKey: .brandColor)
        try c.encode(tagline, forKey: .tagline)
        try c.encode(title, forKey: .title)
        try c.encode(logoUrl, forKey: .logoUrl)
        try c.encode(coverUrl, forKey: .coverUrl)
        try c.encode(backgroundStyle, forKey: .backgroundStyle)
        try c.encode(buttonTint, forKey: .buttonTint)
        try c.encodeIfPresent(actions, forKey: .actions)
        try c.encodeIfPresent(primaryActionId, forKey: .primaryActionId)
    }
}

extension BrandingSave {
    /// Whether the page read back after saving matches what was sent.
    func isKept(in saved: MappedExperience) -> Bool {
        saved.brandColor?.nilIfBlank == brandColor && saved.tagline?.nilIfBlank == tagline
            // Without a title the server answers with the location's name.
            && (title == nil || saved.title == title)
            && saved.logoUrl?.nilIfBlank == logoUrl && saved.coverUrl?.nilIfBlank == coverUrl
            && saved.backgroundStyle == backgroundStyle && saved.buttonTint == buttonTint
    }
}

enum PageSaveError: LocalizedError {
    /// Sent, but the page couldn't be read back.
    case unconfirmed
    /// The server said yes but kept something else.
    case notKept

    var errorDescription: String? {
        switch self {
        case .unconfirmed:
            t("tapMobile.pageSave.unconfirmed",
              default: "Your changes were sent, but the app couldn't check that they were saved. Check your connection, then open this page again.")
        case .notKept:
            t("tapMobile.pageSave.notKept", default: "Some of your changes weren't saved. Please try again.")
        }
    }

    /// This error's own message, or the screen's usual one for any other error.
    static func message(for error: Error, otherwise key: String) -> String {
        (error as? PageSaveError)?.errorDescription ?? t(key)
    }
}

// MARK: - Store

/// Shared page-config state — replaces `usePageConfig` / `usePageConfigUpdate`.
///
/// Authenticated users read/write `/api/tap/page-config`; guests read/write
/// their draft in the guest session. The payload is decoded without key
/// conversion (`getRaw`) so action metadata keys are preserved verbatim.
@Observable
@MainActor
final class PageConfigStore {
    private(set) var response: PageConfigResponse?
    private(set) var isLoading = false
    private(set) var error: String?
    /// Only the newest load may publish: an older one can belong to another location.
    @ObservationIgnored private var loadID = 0

    var actions: [PageConfigAction] { response?.config.actions ?? [] }
    var experience: MappedExperience? { response?.experience }
    var primaryActionId: String? { response?.config.primaryActionId }

    func action(ofType type: String) -> PageConfigAction? {
        actions.first { $0.actionType == type }
    }

    func clear() {
        loadID += 1
        isLoading = false
        response = nil
        error = nil
    }

    func load(api: APIClient, session: SessionStore, force: Bool = false) async {
        guard session.hasTenant || (session.isGuest && session.guestToken != nil) else {
            clear()
            return
        }
        if isLoading && !force { return }
        loadID += 1
        let id = loadID
        isLoading = true
        defer { if loadID == id { isLoading = false } }
        do {
            let loaded: PageConfigResponse
            if session.isGuest, let token = session.guestToken {
                loaded = Self.map(try await GuestSessionManager.getSession(token: token))
            } else {
                loaded = try await api.getRaw(APIRoutes.PageConfig.config)
            }
            guard loadID == id else { return }
            response = loaded
            error = nil
        } catch is CancellationError {
        } catch {
            guard loadID == id, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    /// Saves go to the location this page was loaded from, even if the user has since switched.
    private func savePath() throws -> String {
        guard let id = experience?.id.nilIfBlank else { throw APIError.noLocation }
        return queryPath(APIRoutes.PageConfig.config, [("locationId", id)])
    }

    /// Saves the page's complete set of actions.
    func saveActions(_ actions: [PageConfigAction], api: APIClient, session: SessionStore) async throws {
        try await update(PageConfigUpdate(actions: actions.map { PageConfigActionUpdate($0) }), api: api, session: session)
    }

    /// Sends an update, then refetches. `actions` is the complete set: any left out are deleted.
    func update(_ payload: PageConfigUpdate, api: APIClient, session: SessionStore) async throws {
        let sent = payload.actions
        if session.isGuest, let token = session.guestToken {
            var guestUpdate = GuestSessionUpdate()
            var branding: [String: JSONValue] = [:]
            if let v = payload.name { branding["businessName"] = .string(v) }
            if let v = payload.brandColor { branding["brandColor"] = .string(v) }
            if let v = payload.tagline { branding["tagline"] = .string(v) }
            if let v = payload.logoUrl { branding["logoUrl"] = .string(v) }
            if let v = payload.coverUrl { branding["coverUrl"] = .string(v) }
            if let v = payload.backgroundStyle { branding["backgroundStyle"] = .string(v) }
            if let v = payload.buttonTint { branding["buttonTint"] = .string(v) }
            if !branding.isEmpty { guestUpdate.draftBranding = .object(branding) }
            if let actions = payload.actions {
                guestUpdate.draftExperience = .object(["actions": try .from(actions)])
            }
            try await GuestSessionManager.updateSession(token: token, update: guestUpdate)
        } else {
            var payload = payload
            payload.actions = payload.actions.map { PageConfigActionUpdate.deletingMissing($0, from: actions) }
            try await api.send(try savePath(), method: .put, body: payload)
        }
        try await confirm(api: api, session: session) { saved in
            (sent ?? []).allSatisfy { $0.isKept(in: saved.config.actions) }
        }
    }

    /// Saves landing-page branding (use-tap-branding.ts). Unlike `update`, empty
    /// optional fields are sent as explicit `null` so they can be cleared.
    func saveBranding(_ branding: BrandingSave, api: APIClient, session: SessionStore) async throws {
        if session.isGuest, let token = session.guestToken {
            let draft: JSONValue = [
                "brandColor": .optional(branding.brandColor), "tagline": .optional(branding.tagline),
                "title": .optional(branding.title), "logoUrl": .optional(branding.logoUrl),
                "coverUrl": .optional(branding.coverUrl), "backgroundStyle": .string(branding.backgroundStyle),
                "buttonTint": .string(branding.buttonTint),
            ]
            var guestUpdate = GuestSessionUpdate(draftBranding: draft)
            if let actions = branding.actions {
                guestUpdate.draftExperience = .object(["actions": try .from(actions)])
            }
            try await GuestSessionManager.updateSession(token: token, update: guestUpdate)
        } else {
            try await api.send(try savePath(), method: .put, body: branding)
        }
        try await confirm(api: api, session: session) { saved in
            branding.isKept(in: saved.experience) && (branding.actions ?? []).allSatisfy { $0.isKept(in: saved.config.actions) }
        }
    }

    /// Reads the page back after a save. The server answers "saved" even when its database
    /// refused a change, so what it returns is compared with what was sent.
    private func confirm(api: APIClient, session: SessionStore, _ isKept: (PageConfigResponse) -> Bool = { _ in true }) async throws {
        let id = experience?.id
        await load(api: api, session: session, force: true)
        if error != nil { await load(api: api, session: session, force: true) }
        guard error == nil else { throw PageSaveError.unconfirmed }
        // The user may have switched location meanwhile.
        guard let response, response.experience.id == id else { return }
        guard isKept(response) else { throw PageSaveError.notKept }
    }

    /// Saves guest Wi-Fi so customers' phones get it (see `WifiSave`), then refetches.
    func saveWifi(_ details: WifiDetails, wasOpen: Bool, api: APIClient, session: SessionStore) async throws {
        let existing = action(ofType: "wifi")
        let nextSortOrder = (actions.map(\.sortOrder).max() ?? -1) + 1
        if session.isGuest {
            var actions = actionUpdates(excluding: ["wifi"])
            actions.append(PageConfigActionUpdate(
                id: existing?.id, actionType: "wifi", label: existing?.label ?? "Wi-Fi", url: nil,
                sortOrder: existing?.sortOrder ?? nextSortOrder, isEnabled: details.enabled,
                icon: existing?.icon, metadata: details.metadata(updating: existing?.metadata)
            ))
            try await update(PageConfigUpdate(actions: actions), api: api, session: session)
            return
        }
        guard let locationId = experience?.id.nilIfBlank else { throw URLError(.badURL) }
        let wasPrimary = existing != nil && existing?.id == primaryActionId
        let body = WifiSave(details, replacing: existing, wasOpen: wasOpen, nextSortOrder: nextSortOrder)
        try await api.send(APIRoutes.Locations.detail(locationId), method: .put, body: body)
        try await confirm(api: api, session: session)
        // Going open replaces the action, so point the page's main button at the new one.
        if wasPrimary, experience?.id == locationId, let id = action(ofType: "wifi")?.id, id != existing?.id {
            try await update(PageConfigUpdate(primaryActionId: id), api: api, session: session)
        }
    }

    /// All actions except `types`, unchanged — the base for "replace these actions" saves.
    func actionUpdates(excluding types: Set<String>) -> [PageConfigActionUpdate] {
        actions.filter { !types.contains($0.actionType) }.map { PageConfigActionUpdate($0) }
    }

    /// Replaces the metadata of the action of `type`, creating a disabled-then-enabled
    /// action if it doesn't exist yet (mirrors RN `buildUpdatedActions`).
    func updateActionMetadata(
        type: String,
        defaultLabel: String,
        api: APIClient,
        session: SessionStore,
        transform: (JSONValue) -> JSONValue
    ) async throws {
        var base = actions
        if !base.contains(where: { $0.actionType == type }) {
            base.append(PageConfigAction(
                id: "", actionType: type, label: defaultLabel, url: nil,
                sortOrder: base.count, isEnabled: false, icon: nil, metadata: .object([:])
            ))
        }
        let updated = base.map { action -> PageConfigActionUpdate in
            guard action.actionType == type else { return PageConfigActionUpdate(action) }
            return PageConfigActionUpdate(action, metadata: transform(action.metadata ?? .object([:])), isEnabled: true)
        }
        try await update(PageConfigUpdate(actions: updated), api: api, session: session)
    }

    /// Guest drafts are stored as sent, so new actions have no id. Give them one here: without
    /// it none of the draft's actions could be read, and the next save would erase them.
    static func guestActions(_ draft: JSONValue?) -> [PageConfigAction] {
        (draft?.arrayValue ?? []).compactMap { value in
            var value = value
            if value["id"]?.stringValue?.nilIfBlank == nil { value["id"] = .string(UUID().uuidString) }
            return try? value.decode(as: PageConfigAction.self)
        }
    }

    private static func map(_ guest: GuestSessionData) -> PageConfigResponse {
        let branding = guest.draftBranding ?? .object([:])
        let actions = guestActions(guest.draftExperience?["actions"])
        let name = branding["businessName"]?.stringValue ?? "My Business"
        func str(_ key: String) -> String? { branding[key]?.stringValue }
        return PageConfigResponse(
            config: PageConfigData(
                actions: actions,
                branding: PageConfigBranding(
                    name: branding["businessName"]?.stringValue, logoUrl: str("logoUrl"), coverUrl: str("coverUrl"),
                    brandColor: str("brandColor"), tagline: str("tagline"),
                    backgroundStyle: str("backgroundStyle") ?? "default", buttonTint: str("buttonTint") ?? "auto"
                ),
                primaryActionId: nil, settings: nil
            ),
            experience: MappedExperience(
                id: guest.id, name: name, isActive: true, assignedDeviceCount: 0,
                brandColor: str("brandColor"), tagline: str("tagline"), title: str("title"),
                logoUrl: str("logoUrl"), coverUrl: str("coverUrl"),
                backgroundStyle: str("backgroundStyle") ?? "default", buttonTint: str("buttonTint") ?? "auto",
                settings: nil, actions: actions
            )
        )
    }
}
