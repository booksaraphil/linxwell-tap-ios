import SwiftUI

// MARK: - My business

/// One business opens straight to its locations and team. Two or more are listed first.
struct MyBusinessView: View {
    @Environment(LocationStore.self) private var store

    var body: some View {
        Group {
            if store.groups.count > 1 {
                BusinessList()
            } else if let group = store.groups.first {
                BusinessDetailView(groupId: group.id)
            } else {
                noLocations
            }
        }
        // With nothing to show, a failure must not look like an account with no locations.
        .loadState(isLoading: store.isLoading,
                   hasContent: store.hasLoaded && (store.error == nil || !store.groups.isEmpty), error: store.error) {
            await store.load(businesses: true)
        }
        .task { await store.load(businesses: true) }
    }

    private var noLocations: some View {
        List {}
            .navigationTitle(t("tapMobile.profile.myBusinessTitle"))
            .overlay {
                if store.hasLoaded && store.error == nil {
                    ContentUnavailableView {
                        Label(t("tapMobile.locations.emptyTitle"), systemImage: "storefront")
                    } description: { Text(t("tapMobile.locations.emptyBody")) } actions: {
                        AddLocationButton(title: t("tapMobile.locations.addFirstLocation")).buttonStyle(.borderedProminent)
                    }
                }
            }
    }
}

private struct BusinessList: View {
    @Environment(LocationStore.self) private var store
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @State private var actions = BusinessActions()

    /// The business in use comes first.
    private var groups: [BusinessGroup] {
        let current = store.currentGroup?.id
        return store.groups.filter { $0.id == current } + store.groups.filter { $0.id != current }
    }

    var body: some View {
        List {
            Section {
                Text(t("tapMobile.myBusiness.listSubtitle",
                       default: "Every business you belong to. Open one to see its locations and team."))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            ForEach(groups) { group in
                Section {
                    NavigationLink(value: ProfileRoute.business(id: group.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name).font(.headline)
                            Text(group.locationCount).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .renameActions(group, actions)
                    .listRowBackground(rowBackground(isCurrent: group.id == store.currentGroup?.id))

                    ForEach(group.locations) { location in
                        Button { open(location, in: group) } label: {
                            LocationSummary(location: location, showsContact: false,
                                            isCurrent: location.id == session.currentLocationId)
                        }
                        .foregroundStyle(.primary)
                        .locationActions(location, actions)
                    }
                    AddLocationButton(businessId: group.businessId)
                    NavigationLink(value: ProfileRoute.business(id: group.id)) {
                        Label(t("tapMobile.profile.manageTeamTitle"), systemImage: "person.2")
                    }
                }
            }
        }
        .navigationTitle(t("tapMobile.locationSwitcher.myBusinesses"))
        .refreshable { await store.load(businesses: true) }
        .businessActions(actions)
    }

    /// A blue edge marks the business in use.
    private func rowBackground(isCurrent: Bool) -> some View {
        Color(uiColor: .secondarySystemGroupedBackground)
            .overlay(alignment: .leading) { if isCurrent { Theme.brandBlue.frame(width: 4) } }
    }

    private func open(_ location: TapLocation, in group: BusinessGroup) {
        let isElsewhere = group.id != store.currentGroup?.id
        if router.switchLocation(to: location.id, session: session), isElsewhere {
            router.profilePath.append(.business(id: group.id))
        }
    }
}

// MARK: - Detail

struct BusinessDetailView: View {
    let groupId: String

    @Environment(LocationStore.self) private var store
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(AuthManager.self) private var auth
    @State private var actions = BusinessActions()

    var body: some View {
        if let group = store.groups.first(where: { $0.id == groupId }) {
            detail(group)
        } else {
            ContentUnavailableView(t("tapMobile.locations.emptyTitle"), systemImage: "storefront")
        }
    }

    private func detail(_ group: BusinessGroup) -> some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name).font(.title2.bold())
                        Text(group.locationCount).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if actions.canRename(group, session: session) {
                        Button { actions.startRenaming(group) } label: { Image(systemName: "pencil") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(BusinessActions.renameTitle)
                    }
                }
                .listRowBackground(Color.clear)
            }

            Section {
                ForEach(group.locations) { location in
                    row(location).locationActions(location, actions)
                }
                AddLocationButton(businessId: group.businessId)
            } header: {
                Text(t("tapMobile.locations.headerTitle"))
            } footer: {
                if group.locations.count < 2 {
                    Text(t("tapMobile.myBusiness.addSecondLocation", default: "Add a second location to manage them separately."))
                }
            }

            Section {
                if !session.isGuest, !auth.email.isEmpty {
                    LabeledContent(auth.email, value: t("tapMobile.myBusiness.owner", default: "Owner"))
                }
                NavigationLink(value: ProfileRoute.team) {
                    Label(t("tapMobile.profile.manageTeamTitle"), systemImage: "person.2")
                }
            } header: {
                Text(t("tapMobile.team.headerTitle"))
            } footer: {
                if store.groups.count > 1 {
                    Text(t("tapMobile.myBusiness.teamIsShared", default: "Your team is shared by all your businesses."))
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("tapMobile.myBusiness.infoTitle", default: "Locations or a new business?")).font(.subheadline.bold())
                    Text(t("tapMobile.myBusiness.infoBody",
                           default: "Add a location for another branch of the same business. Add a separate business for something with its own name. Each location has its own page, Wi-Fi, services and feedback."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle(t("tapMobile.profile.myBusinessTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.load(businesses: true) }
        .businessActions(actions)
    }

    private func row(_ location: TapLocation) -> some View {
        let isCurrent = location.id == session.currentLocationId
        return VStack(alignment: .leading, spacing: 10) {
            LocationSummary(location: location, showsContact: true, isCurrent: isCurrent && store.locations.count > 1)
            if !isCurrent || !session.isGuest {
                HStack(spacing: 8) {
                    if !isCurrent {
                        Button(t("tapMobile.myBusiness.open", default: "Open")) {
                            router.switchLocation(to: location.id, session: session)
                        }
                        .accessibilityLabel(t("tapMobile.locations.switchAccessibility"))
                    }
                    if !session.isGuest {
                        Button(t("tapMobile.locations.editDetailsButton")) { actions.editing = location }
                            .accessibilityLabel(t("tapMobile.locations.editDetailsAccessibility"))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Rows

private struct LocationSummary: View {
    let location: TapLocation
    let showsContact: Bool
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(systemImage: "mappin.and.ellipse", size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(location.name).font(.subheadline.bold())
                if let address = location.addressSummary.nilIfBlank { detail(address) }
                if showsContact {
                    if let email = location.email?.nilIfBlank { detail(email) }
                    if let phone = location.telephone?.nilIfBlank { detail(phone) }
                }
            }
            Spacer(minLength: 4)
            if isCurrent {
                StatusPill(label: t("tapMobile.myBusiness.current", default: "Current"), variant: .info)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}

private struct AddLocationButton: View {
    var title = t("tapMobile.locationSwitcher.addLocation")
    var businessId: String?
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button { router.addLocation = AddLocationRequest(businessId: businessId) } label: {
            Label(title, systemImage: "plus")
        }
    }
}

// MARK: - Rename, edit and remove

/// What the user is changing on a My business screen.
@Observable
@MainActor
private final class BusinessActions {
    struct Removal {
        let location: TapLocation
        let card: LocationStore.LoyaltyCard
    }

    static var renameTitle: String { t("tapMobile.myBusiness.rename", default: "Rename business") }

    var editing: TapLocation?
    var isRenaming = false
    private var renameTarget: BusinessGroup?
    var newName = ""
    var removal: Removal?
    var isBusy = false
    var errorMessage: String?

    func canRename(_ group: BusinessGroup, session: SessionStore) -> Bool {
        group.businessId != nil && !session.isGuest
    }

    /// The server refuses to remove the primary location.
    func canRemove(_ location: TapLocation, store: LocationStore, session: SessionStore) -> Bool {
        !session.isGuest && location.isPrimary != true && store.locations.count > 1
    }

    func startRenaming(_ group: BusinessGroup) {
        newName = group.name
        renameTarget = group
        isRenaming = true
    }

    func rename(in store: LocationStore) async {
        guard let businessId = renameTarget?.businessId, let name = newName.nilIfBlank, name != renameTarget?.name else { return }
        guard name.count <= 80 else {
            errorMessage = t("tapMobile.myBusiness.nameTooLong", default: "Use 80 characters or fewer.")
            return
        }
        await run { try await store.rename(businessId: businessId, to: name) }
    }

    /// Finds out first what would happen to the location's loyalty customers.
    func startRemoving(_ location: TapLocation, in store: LocationStore) async {
        await run {
            let card = try await store.loyaltyCard(of: location)
            if card == .shared {
                self.errorMessage = t("tapMobile.myBusiness.sharedCard",
                                      default: "Other locations use this location's loyalty card. Stop sharing it on the Loyalty page of the website before you remove this location.")
            } else {
                self.removal = Removal(location: location, card: card)
            }
        }
    }

    func remove(_ location: TapLocation, in store: LocationStore) async {
        await run { try await store.remove(location) }
    }

    private func run(_ work: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do { try await work() } catch { errorMessage = error.localizedDescription }
    }
}

private extension View {
    func renameActions(_ group: BusinessGroup, _ actions: BusinessActions) -> some View {
        modifier(RenameActions(group: group, actions: actions))
    }

    func locationActions(_ location: TapLocation, _ actions: BusinessActions) -> some View {
        modifier(LocationActions(location: location, actions: actions))
    }

    func businessActions(_ actions: BusinessActions) -> some View {
        modifier(BusinessActionDialogs(actions: actions))
    }
}

/// The same items as swipe actions and in a context menu.
private struct RenameActions: ViewModifier {
    let group: BusinessGroup
    let actions: BusinessActions
    @Environment(SessionStore.self) private var session

    func body(content: Content) -> some View {
        content
            .swipeActions { items }
            .contextMenu { items }
    }

    @ViewBuilder
    private var items: some View {
        if actions.canRename(group, session: session) {
            Button { actions.startRenaming(group) } label: { Label(BusinessActions.renameTitle, systemImage: "pencil") }
                .tint(Theme.brandBlue)
        }
    }
}

private struct LocationActions: ViewModifier {
    let location: TapLocation
    let actions: BusinessActions
    @Environment(LocationStore.self) private var store
    @Environment(SessionStore.self) private var session

    func body(content: Content) -> some View {
        content
            .swipeActions(allowsFullSwipe: false) { items }
            .contextMenu { items }
    }

    @ViewBuilder
    private var items: some View {
        if actions.canRemove(location, store: store, session: session) {
            // Not `role: .destructive`: a swipe would drop the row before the user confirms.
            Button { Task { await actions.startRemoving(location, in: store) } } label: {
                Label(t("tapMobile.locations.removeLocation"), systemImage: "trash")
            }
            .tint(.red)
        }
        if !session.isGuest {
            Button { actions.editing = location } label: {
                Label(t("tapMobile.locations.editDetailsButton"), systemImage: "pencil")
            }
            .tint(Theme.brandBlue)
        }
    }
}

private struct BusinessActionDialogs: ViewModifier {
    @Bindable var actions: BusinessActions
    @Environment(LocationStore.self) private var store

    func body(content: Content) -> some View {
        content
            .overlay { if actions.isBusy { ProgressView().controlSize(.large) } }
            .disabled(actions.isBusy)
            .sheet(item: $actions.editing) { EditLocationSheet(location: $0) }
            .alert(BusinessActions.renameTitle, isPresented: $actions.isRenaming) {
                TextField(t("tapMobile.locationSwitcher.businessName"), text: $actions.newName)
                Button(t("mobile.common.cancel"), role: .cancel) {}
                Button(t("mobile.common.save")) { Task { await actions.rename(in: store) } }
            }
            .confirmationDialog(
                actions.removal.map { t("tapMobile.myBusiness.removeTitle", default: "Remove") + " \($0.location.name)?" } ?? "",
                isPresented: isPresent($actions.removal), titleVisibility: .visible, presenting: actions.removal
            ) { removal in
                Button(t("tapMobile.locations.removeLocation"), role: .destructive) {
                    Task { await actions.remove(removal.location, in: store) }
                }
                Button(t("mobile.common.cancel"), role: .cancel) {}
            } message: { removal in
                Text(removal.card == .own
                     ? t("tapMobile.myBusiness.removeOwnCard",
                         default: "This permanently deletes the page and its loyalty customers. This can't be undone.")
                     : t("tapMobile.myBusiness.removeBorrowedCard",
                         default: "This permanently deletes the page. The loyalty card it shares stays at your other locations. This can't be undone."))
            }
            .errorAlert($actions.errorMessage)
    }

    private func isPresent<Value>(_ item: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}
