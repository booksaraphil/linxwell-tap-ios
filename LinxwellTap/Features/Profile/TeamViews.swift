import SwiftUI

// MARK: - Models + API (use-team.ts)

/// `/api/team/invites` rows — decoded with `.convertFromSnakeCase`.
private struct TeamInviteRow: Decodable, Identifiable, Hashable {
    var id: String
    var email: String
    var role: String
    var status: String
    var createdAt: String?
    var acceptedAt: String?
    var clerkUserId: String?
    var locationIds: [String]?
}

private struct TeamInvitesResponse: Decodable { let invites: [TeamInviteRow]? }

/// The API expects `location_ids` (snake_case). Empty means every location.
private struct InviteBody: Encodable {
    let email: String
    let role: String
    let locationIds: [String]
    enum CodingKeys: String, CodingKey { case email, role, locationIds = "location_ids" }
}

/// PATCH body, with the same `location_ids`.
private struct MemberUpdateBody: Encodable {
    let role: String
    let locationIds: [String]
    enum CodingKeys: String, CodingKey { case role, locationIds = "location_ids" }
}

private extension APIClient {
    func teamInvites() async throws -> [TeamInviteRow] {
        let response: TeamInvitesResponse = try await get("/api/team/invites")
        return response.invites ?? []
    }
}

extension APIClient {
    func inviteTeamMember(email: String, role: String, locationIds: [String]) async throws {
        try await send(APIRoutes.Team.invites, method: .post,
                       body: InviteBody(email: email, role: role, locationIds: locationIds))
    }
}

// MARK: - Team ((profile-stack)/team.tsx)

struct TeamView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        if session.isGuest {
            GuestGate(title: "Sign up to invite your team", description: "Create an account to add team members and manage access.")
                .navigationTitle(t("tapMobile.team.headerTitle"))
        } else {
            TeamList()
        }
    }
}

private struct TeamList: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(AuthManager.self) private var auth
    @Environment(LocationStore.self) private var store

    @State private var rows: [TeamInviteRow] = []
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var showInvite = false
    @State private var editing: TeamInviteRow?
    @State private var pendingRemove: TeamInviteRow?
    @State private var pendingCancel: TeamInviteRow?
    @State private var errorMessage: String?

    private var members: [TeamInviteRow] { rows.filter { $0.status == "accepted" && $0.clerkUserId != nil } }
    private var invites: [TeamInviteRow] { rows.filter { $0.status == "pending" } }

    var body: some View {
        List {
            Section(t("tapMobile.team.sectionActive")) {
                HStack(spacing: 12) {
                    Image(systemName: "crown.fill").foregroundStyle(.orange)
                        .frame(width: 36, height: 36).background(Color.orange.opacity(0.15), in: Circle())
                    Text(auth.email).font(.subheadline.weight(.medium)).lineLimit(1)
                    Spacer()
                    StatusPill(label: t("tapMobile.team.youBadge"), variant: .info)
                    roleBadge("owner")
                }
                ForEach(members) { member in
                    HStack(spacing: 12) {
                        InitialsAvatar(name: String(member.email.split(separator: "@").first?.prefix(2) ?? ""), size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(member.email).font(.subheadline.weight(.medium)).lineLimit(1)
                            Text(locationLabel(member)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        roleBadge(member.role)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = member }
                    .swipeActions {
                        Button(role: .destructive) { pendingRemove = member } label: {
                            Label(t("tapMobile.team.removeMemberButton"), systemImage: "trash")
                        }
                        .accessibilityLabel(t("tapMobile.team.removeMemberAccessibility"))
                        Button { editing = member } label: { Label(t("tapMobile.team.editMemberButton"), systemImage: "pencil") }
                            .tint(Theme.brandBlue)
                            .accessibilityLabel(t("tapMobile.team.editMemberAccessibility"))
                    }
                }
            }

            if !invites.isEmpty {
                Section(t("tapMobile.team.sectionPendingInvites")) {
                    ForEach(invites) { invite in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(invite.email).font(.subheadline.weight(.medium)).lineLimit(1)
                                Text(t("tapMobile.team.invitedDate", ["date": Formatting.mediumDate(invite.createdAt)]))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            roleBadge(invite.role)
                        }
                        .swipeActions {
                            Button(role: .destructive) { pendingCancel = invite } label: {
                                Label(t("tapMobile.team.cancelInviteButton"), systemImage: "xmark")
                            }
                            .accessibilityLabel(t("tapMobile.team.cancelInviteAccessibility"))
                        }
                    }
                }
            }

            if hasLoaded && members.isEmpty && invites.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label(t("tapMobile.team.justYou", default: "Just you so far"), systemImage: "person.2")
                    } description: { Text(t("tapMobile.team.emptyBody")) } actions: {
                        Button(t("tapMobile.team.sendFirstInvite")) { showInvite = true }.buttonStyle(.borderedProminent)
                    }
                    .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle(t("tapMobile.team.headerTitle"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showInvite = true } label: { Label(t("tapMobile.team.inviteButton"), systemImage: "person.badge.plus") }
                    .accessibilityLabel(t("tapMobile.team.inviteAccessibility"))
            }
        }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: loadError) { await load() }
        .refreshable { await load() }
        .task(id: session.tenantId) { await load() }
        .sheet(isPresented: $showInvite) {
            InviteSheet(locations: store.locations) { email, role, locationIds in
                try await api.inviteTeamMember(email: email, role: role, locationIds: locationIds)
                await load()
            }
        }
        .sheet(item: $editing) { member in
            EditMemberSheet(member: member, locations: store.locations) { role, locationIds in
                try await api.send("/api/team/invites/\(member.id)", method: .patch,
                                   body: MemberUpdateBody(role: role, locationIds: locationIds))
                await load()
            }
        }
        .confirmationDialog(t("tapMobile.team.removeAlertTitle"),
                            isPresented: Binding(get: { pendingRemove != nil }, set: { if !$0 { pendingRemove = nil } }),
                            titleVisibility: .visible, presenting: pendingRemove) { member in
            Button(t("tapMobile.team.removeAlertConfirm"), role: .destructive) {
                Task { await delete(member.id, failure: t("tapMobile.team.errorRemoveMember")) }
            }
            Button(t("tapMobile.team.removeAlertCancel"), role: .cancel) {}
        } message: { member in Text(t("tapMobile.team.removeAlertBody", ["email": member.email])) }
        .confirmationDialog(t("tapMobile.team.cancelInviteAlertTitle"),
                            isPresented: Binding(get: { pendingCancel != nil }, set: { if !$0 { pendingCancel = nil } }),
                            titleVisibility: .visible, presenting: pendingCancel) { invite in
            Button(t("tapMobile.team.cancelInviteAlertConfirm"), role: .destructive) {
                Task { await delete(invite.id, failure: t("tapMobile.team.errorCancelInvite")) }
            }
            Button(t("tapMobile.team.cancelInviteAlertKeep"), role: .cancel) {}
        } message: { invite in Text(t("tapMobile.team.cancelInviteAlertBody", ["email": invite.email])) }
        .errorAlert($errorMessage)
    }

    private func roleBadge(_ role: String) -> some View {
        StatusPill(label: role.uppercased(), variant: role == "owner" ? .info : (role == "manager" ? .success : .neutral))
    }

    private func locationLabel(_ member: TeamInviteRow) -> String {
        let count = member.locationIds?.count ?? 0
        return count == 0 ? t("tapMobile.team.locationLabel_all") : t("tapMobile.team.locationLabel", ["count": count])
    }

    private func load() async {
        guard session.hasTenant else { hasLoaded = true; return }
        isLoading = true
        defer { isLoading = false }
        do {
            rows = try await api.teamInvites()
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func delete(_ id: String, failure: String) async {
        do {
            try await api.send("/api/team/invites/\(id)", method: .delete)
            await load()
        } catch {
            errorMessage = failure
        }
    }
}

private struct RolePicker: View {
    @Binding var role: String

    var body: some View {
        Picker(t("tapMobile.team.roleLabel"), selection: $role) {
            Text(t("tapMobile.team.roleManager")).tag("manager")
            Text(t("tapMobile.team.roleViewer")).tag("viewer")
        }
        .pickerStyle(.segmented)
        Text(role == "manager" ? t("tapMobile.team.roleManagerDesc") : t("tapMobile.team.roleViewerDesc"))
            .font(.caption).foregroundStyle(.secondary)
    }
}

/// Which locations a member can use. Hidden with one: there is nothing to choose.
private struct LocationPicker: View {
    let locations: [TapLocation]
    @Binding var selected: Set<String>

    var body: some View {
        if locations.count > 1 {
            Section {
                ForEach(locations) { location in
                    let isSelected = selected.contains(location.id)
                    Button {
                        if isSelected { selected.remove(location.id) } else { selected.insert(location.id) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(location.name).foregroundStyle(.primary)
                                if let business = location.businessName?.nilIfBlank, business != location.name {
                                    Text(business).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if isSelected { Image(systemName: "checkmark").foregroundStyle(Theme.brandBlue) }
                        }
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            } header: {
                Text(t("tapMobile.team.locationsLabel"))
            } footer: {
                Text(t("tapMobile.team.locationsHint"))
            }
        }
    }
}

private struct InviteSheet: View {
    let locations: [TapLocation]
    let onSend: (String, String, [String]) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var role = "manager"
    @State private var selected: Set<String> = []
    @State private var isSending = false
    @State private var errorMessage: String?
    @FocusState private var emailFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section(t("tapMobile.team.emailLabel")) {
                    TextField(t("tapMobile.team.emailPlaceholder"), text: $email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($emailFocused)
                }
                Section(t("tapMobile.team.roleLabel")) { RolePicker(role: $role) }
                LocationPicker(locations: locations, selected: $selected)
            }
            .navigationTitle(t("tapMobile.team.inviteModalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("tapMobile.team.inviteModalCancelButton")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSending ? t("tapMobile.team.inviteModalSendingButton") : t("tapMobile.team.inviteModalSendButton")) {
                        Task { await send() }
                    }
                    .disabled(email.nilIfBlank == nil || isSending)
                }
            }
            .onAppear { emailFocused = true }
            .errorAlert($errorMessage)
        }
    }

    private func send() async {
        guard let address = email.nilIfBlank?.lowercased() else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await onSend(address, role, locations.map(\.id).filter(selected.contains))
            dismiss()
        } catch {
            // The server says why, such as an invite already pending.
            errorMessage = (error as? APIError)?.errorDescription ?? t("tapMobile.team.errorSendInvite")
        }
    }
}

private struct EditMemberSheet: View {
    let member: TeamInviteRow
    let locations: [TapLocation]
    let onSave: (String, [String]) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var role = "manager"
    @State private var selected: Set<String> = []
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(t("tapMobile.team.roleLabel")) { RolePicker(role: $role) }
                LocationPicker(locations: locations, selected: $selected)
            }
            .navigationTitle(t("tapMobile.team.editMemberModalTitle", ["email": member.email]))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("tapMobile.team.editMemberModalCancelButton")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? t("tapMobile.team.editMemberModalSavingButton") : t("tapMobile.team.editMemberModalSaveButton")) {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                }
            }
            .onAppear {
                role = member.role == "viewer" ? "viewer" : "manager"
                selected = Set(member.locationIds ?? [])
            }
            .errorAlert($errorMessage)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            // Preserve location order as listed.
            try await onSave(role, locations.map(\.id).filter(selected.contains))
            dismiss()
        } catch {
            errorMessage = t("tapMobile.team.errorUpdateMember")
        }
    }
}
