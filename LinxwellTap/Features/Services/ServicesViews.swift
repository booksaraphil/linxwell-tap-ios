import SwiftUI

// MARK: - Models (ports use-services.ts + [menuId].tsx types)

struct MenuItemAddOn: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString.lowercased()
    var name: String = ""
    var price: Double = 0
}

struct MenuItem: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString.lowercased()
    var name: String = ""
    var description: String = ""
    var price: Double = 0
    var duration: Int = 0
    var available: Bool = true
    var photoUrl: String?
    var dietaryTags: [String] = []
    var allergens: [String] = []
    var addOns: [MenuItemAddOn]?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString.lowercased()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        price = try c.decodeIfPresent(Double.self, forKey: .price) ?? 0
        duration = try c.decodeIfPresent(Int.self, forKey: .duration) ?? 0
        available = try c.decodeIfPresent(Bool.self, forKey: .available) ?? true
        photoUrl = try c.decodeIfPresent(String.self, forKey: .photoUrl)
        dietaryTags = try c.decodeIfPresent([String].self, forKey: .dietaryTags) ?? []
        allergens = try c.decodeIfPresent([String].self, forKey: .allergens) ?? []
        addOns = try c.decodeIfPresent([MenuItemAddOn].self, forKey: .addOns)
    }
}

struct MenuSection: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString.lowercased()
    var name: String = ""
    var items: [MenuItem] = []

    init(name: String = "") { self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString.lowercased()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        items = try c.decodeIfPresent([MenuItem].self, forKey: .items) ?? []
    }
}

struct MenuSettings: Codable, Hashable {
    var coverUrl: String?
    var backgroundColor: String?
    var primaryColor: String?
    var accentColor: String?
    var welcomeText: String?
    var disclaimer: String?
    var showCalories: Bool?
    var currency: String?
    var scheduleEnabled: Bool?
    var scheduleDays: [String]?
    var scheduleStartTime: String?
    var scheduleEndTime: String?
    var locationIds: [String]?
    var photoMenu: Bool?
}

struct ServiceMenu: Identifiable, Hashable {
    var id: String
    var name: String
    var menuType: String?
    var status: String
    var updatedAt: String
    var itemCount: Int
    var sections: [MenuSection]
    var settings: MenuSettings

    var isPublished: Bool { status == "published" }
    var isFood: Bool { menuType == "food" }

    /// Tolerant parse from the raw action-metadata JSON.
    init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue else { return nil }
        self.id = id
        name = json["name"]?.stringValue ?? ""
        menuType = json["menuType"]?.stringValue
        status = json["status"]?.stringValue ?? "draft"
        updatedAt = json["updatedAt"]?.stringValue ?? ""
        sections = (try? json["sections"]?.decode(as: [MenuSection].self)) ?? []
        settings = (try? json["settings"]?.decode(as: MenuSettings.self)) ?? MenuSettings()
        let sectionItems = sections.reduce(0) { $0 + $1.items.count }
        itemCount = sectionItems > 0 ? sectionItems : (json["services"]?.arrayValue?.count ?? 0)
    }

    init(legacyServices count: Int) {
        id = "legacy"; name = "Services"; menuType = nil; status = "published"
        updatedAt = ""; itemCount = count; sections = []; settings = MenuSettings()
    }
}

extension PageConfigStore {
    /// Menus from the `services` action; wraps legacy flat `services` when no menus exist.
    var serviceMenus: [ServiceMenu] {
        let meta = action(ofType: "services")?.metadata
        let menus = (meta?["menus"]?.arrayValue ?? []).compactMap(ServiceMenu.init(json:))
        if !menus.isEmpty { return menus }
        if let legacy = meta?["services"]?.arrayValue, !legacy.isEmpty {
            return [ServiceMenu(legacyServices: legacy.count)]
        }
        return []
    }

    func updateMenus(api: APIClient, session: SessionStore, transform: @escaping ([JSONValue]) -> [JSONValue]) async throws {
        try await updateActionMetadata(type: "services", defaultLabel: "Services", api: api, session: session) { meta in
            var meta = meta
            if case .object = meta {} else { meta = .object([:]) }
            meta["menus"] = .array(transform(meta["menus"]?.arrayValue ?? []))
            return meta
        }
    }

    func createMenu(name: String, menuType: String, api: APIClient, session: SessionStore) async throws {
        let menu: JSONValue = [
            "id": .string(UUID().uuidString.lowercased()),
            "name": .string(name),
            "menuType": .string(menuType),
            "services": [],
            "status": "draft",
            "updatedAt": .string(Formatting.dayMonth()),
        ]
        try await updateMenus(api: api, session: session) { $0 + [menu] }
    }

    func deleteMenu(_ id: String, api: APIClient, session: SessionStore) async throws {
        try await updateMenus(api: api, session: session) { $0.filter { $0["id"]?.stringValue != id } }
    }

    func togglePublish(_ id: String, api: APIClient, session: SessionStore) async throws {
        try await updateMenus(api: api, session: session) { menus in
            menus.map { menu in
                guard menu["id"]?.stringValue == id else { return menu }
                var menu = menu
                menu["status"] = .string(menu["status"]?.stringValue == "published" ? "draft" : "published")
                menu["updatedAt"] = .string(Formatting.dayMonth())
                return menu
            }
        }
    }
}

// MARK: - List (services/index.tsx)

struct ServicesListView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store
    @Environment(GalleryStore.self) private var gallery

    @State private var showHowItWorks = false
    @State private var showNewMenu = false
    @State private var busyMenuId: String?
    @State private var pendingDelete: ServiceMenu?
    @State private var errorMessage: String?

    var body: some View {
        let menus = store.serviceMenus
        List {
            if !gallery.places.isEmpty {
                Section { GalleryRow() }
                if menus.isEmpty && store.response != nil {
                    emptyState.listRowBackground(Color.clear)
                }
            }
            if !menus.isEmpty {
                Section {
                    ForEach(menus) { menu in
                        MenuRow(menu: menu, isBusy: busyMenuId == menu.id,
                                onToggle: { Task { await toggle(menu) } },
                                onDelete: { pendingDelete = menu })
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t("tapMobile.services.sectionLabel")).font(.caption.bold()).foregroundStyle(Theme.brandBlue)
                        Text(t("tapMobile.services.sectionTitle")).font(.title3.bold()).foregroundStyle(.primary)
                        Text(t("tapMobile.services.sectionBody")).font(.footnote)
                    }
                    .textCase(nil)
                    .padding(.bottom, 4)
                }
            }
        }
        .navigationTitle(t("tapMobile.services.headerTitle"))
        .overlay {
            if menus.isEmpty && store.response != nil {
                // With a Gallery row above, the empty state is a row of the list instead.
                if gallery.places.isEmpty { emptyState }
            } else if store.response == nil {
                if store.isLoading { ProgressView().controlSize(.large) }
                else if let error = store.error {
                    ErrorStateView(message: error) { await store.load(api: api, session: session, force: true) }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                LocationSwitcherMenu { await store.load(api: api, session: session, force: true) }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showHowItWorks = true } label: { Image(systemName: "lightbulb") }
                    .accessibilityLabel(t("tapMobile.services.howItWorksAccessibility"))
                Button { showNewMenu = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(t("tapMobile.services.newMenuAccessibility"))
            }
        }
        .refreshable {
            await store.load(api: api, session: session, force: true)
            await loadGalleryPlaces()
        }
        .task(id: "\(session.generation)|\(session.isSignedIn)") { await loadGalleryPlaces() }
        .sheet(isPresented: $showHowItWorks) { ServicesHowItWorksSheet() }
        .sheet(isPresented: $showNewMenu) {
            NewMenuSheet { name, type in
                try await store.createMenu(name: name, menuType: type, api: api, session: session)
            }
        }
        .confirmationDialog(
            t("tapMobile.services.deleteAlertTitle"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { menu in
            Button(t("tapMobile.services.deleteAlertConfirm"), role: .destructive) {
                Task { await delete(menu) }
            }
        } message: { menu in
            Text(t("tapMobile.services.deleteAlertBody", ["name": menu.name]))
        }
        .errorAlert($errorMessage, title: t("tapMobile.services.errorTitle"))
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(t("tapMobile.services.emptyTitle"), systemImage: "list.bullet.rectangle")
        } description: {
            Text(t("tapMobile.services.emptyBody"))
        } actions: {
            Button(t("tapMobile.services.emptyCreateButton")) { showNewMenu = true }
                .buttonStyle(.borderedProminent)
        }
    }

    private func loadGalleryPlaces() async {
        await gallery.loadPlaces(isSignedIn: session.isSignedIn, generation: session.generation)
    }

    private func toggle(_ menu: ServiceMenu) async {
        busyMenuId = menu.id
        defer { busyMenuId = nil }
        do { try await store.togglePublish(menu.id, api: api, session: session) }
        catch { errorMessage = t("tapMobile.services.errorToggleBody") }
    }

    private func delete(_ menu: ServiceMenu) async {
        do { try await store.deleteMenu(menu.id, api: api, session: session) }
        catch { errorMessage = t("tapMobile.services.errorDeleteBody") }
    }
}

private struct MenuRow: View {
    let menu: ServiceMenu
    let isBusy: Bool
    let onToggle: () -> Void
    let onDelete: () -> Void

    var body: some View {
        NavigationLink(value: ServicesRoute.menuDetail(menuId: menu.id)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(menu.name).font(.headline).lineLimit(1)
                    StatusPill(label: menu.isPublished ? t("tapMobile.services.menuStatusPublished") : t("tapMobile.services.menuStatusDraft"),
                               variant: menu.isPublished ? .success : .neutral)
                    if menu.isFood {
                        StatusPill(label: t("tapMobile.services.menuFoodBadge"), variant: .warning)
                    }
                }
                HStack(spacing: 12) {
                    Text(t("tapMobile.services.menuItemCount", ["count": menu.itemCount]))
                    if !menu.updatedAt.isEmpty {
                        Text(t("tapMobile.services.menuUpdatedAt", ["date": menu.updatedAt]))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive, action: onDelete) {
                Label(t("tapMobile.services.deleteMenuButton"), systemImage: "trash")
            }
            .accessibilityLabel(t("tapMobile.services.deleteMenuAccessibility"))
            Button(action: onToggle) {
                Label(menu.isPublished ? t("tapMobile.services.unpublishButton") : t("tapMobile.services.publishButton"),
                      systemImage: menu.isPublished ? "eye.slash" : "paperplane")
            }
            .tint(Theme.brandBlue)
        }
        .overlay(alignment: .trailing) { if isBusy { ProgressView().padding(.trailing, 24) } }
    }
}

private struct ServicesHowItWorksSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let steps: [(String, Color)] = [
        ("doc.text", .blue), ("clock", .green), ("qrcode.viewfinder", .orange),
        ("sparkles", .purple), ("paintpalette", .pink),
    ]

    var body: some View {
        NavigationStack {
            List {
                Text(t("tapMobile.services.howItWorksModalSubtitle")).foregroundStyle(.secondary).listRowBackground(Color.clear)
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 12) {
                        IconTile(systemImage: step.0, color: step.1, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("tapMobile.services.howItWorksStep\(index + 1)Title")).font(.subheadline.bold())
                            Text(t("tapMobile.services.howItWorksStep\(index + 1)Desc")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .navigationTitle(t("tapMobile.services.howItWorksModalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.done")) { dismiss() } } }
        }
    }
}

private struct NewMenuSheet: View {
    let onCreate: (String, String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @State private var name = ""
    @State private var menuType = "services"
    @State private var saving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(t("tapMobile.services.newMenuModalSubtitle")).foregroundStyle(.secondary) }
                    .listRowBackground(Color.clear)

                Section(t("tapMobile.services.menuNameLabel")) {
                    TextField(t("tapMobile.services.menuNamePlaceholder"), text: $name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                }

                Section(t("tapMobile.services.menuTypeLabel")) {
                    Picker(t("tapMobile.services.menuTypeLabel"), selection: $menuType) {
                        Text("\(t("tapMobile.services.menuTypeServices")) · \(t("tapMobile.services.menuTypeServicesDuration"))").tag("services")
                        Text("\(t("tapMobile.services.menuTypeFood")) · \(t("tapMobile.services.menuTypeFoodAllergens"))").tag("food")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section {
                    Button {
                        dismiss()
                        router.servicesPath.append(.importServices(menuId: nil))
                    } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text(t("tapMobile.services.uploadExistingTitle")).font(.subheadline.bold())
                                Text(t("tapMobile.services.uploadExistingBody")).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "sparkles") }
                    }
                    Button { Task { await create() } } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text(saving ? t("tapMobile.services.creatingButton") : t("tapMobile.services.startFromScratchTitle")).font(.subheadline.bold())
                                Text(t("tapMobile.services.startFromScratchBody")).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "pencil") }
                    }
                    .disabled(saving)
                } footer: {
                    Text(t("tapMobile.services.orDivider"))
                }
            }
            .navigationTitle(t("tapMobile.services.newMenuModalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("tapMobile.services.newMenuModalCancelButton")) { dismiss() } }
            }
            .errorAlert($errorMessage, title: t("tapMobile.services.errorTitle"))
        }
    }

    private func create() async {
        saving = true
        defer { saving = false }
        do {
            try await onCreate(name.nilIfBlank ?? "Untitled Menu", menuType)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Editor (services/[menuId].tsx)

struct ServiceMenuDetailView: View {
    let menuId: String

    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var sections: [MenuSection] = []
    @State private var settings = MenuSettings()
    @State private var didLoad = false
    @State private var dirty = false
    @State private var saving = false
    @State private var errorMessage: String?

    @State private var itemSheet: ItemSheetTarget?
    @State private var showSettings = false
    @State private var showNewSection = false
    @State private var newSectionName = ""
    @State private var confirmDeleteMenu = false
    @State private var sectionToDelete: MenuSection?

    private var menu: ServiceMenu? { store.serviceMenus.first { $0.id == menuId } }
    private var isFood: Bool { menu?.isFood ?? false }

    private struct ItemSheetTarget: Identifiable {
        let id = UUID()
        let sectionId: String
        var item: MenuItem?
    }

    var body: some View {
        Group {
            if let menu {
                editor(menu)
            } else if store.isLoading || store.response == nil {
                ProgressView().controlSize(.large)
            } else {
                ContentUnavailableView(t("tapMobile.menuEditor.backToMenus", default: "Menu not found"), systemImage: "list.bullet.rectangle")
            }
        }
        .navigationTitle(name.isEmpty ? "" : name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: menu?.id, initial: true) { _, _ in loadFromStore() }
        .errorAlert($errorMessage)
    }

    private func loadFromStore() {
        guard let menu, !dirty else { return }
        name = menu.name
        sections = menu.sections
        settings = menu.settings
        didLoad = true
    }

    private func editor(_ menu: ServiceMenu) -> some View {
        List {
            Section(t("tapMobile.menuEditor.itemModalNameLabel")) {
                TextField(t("tapMobile.menuEditor.itemModalNamePlaceholder"), text: Binding(
                    get: { name }, set: { name = $0; dirty = true }
                ))
            }

            ForEach($sections) { $section in
                Section {
                    ForEach(section.items) { item in
                        Button { itemSheet = ItemSheetTarget(sectionId: section.id, item: item) } label: {
                            ItemRow(item: item, isFood: isFood, currency: settings.currency ?? "GBP")
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        section.items.remove(atOffsets: offsets)
                        dirty = true
                    }
                    .onMove { from, to in
                        section.items.move(fromOffsets: from, toOffset: to)
                        dirty = true
                    }
                    Button { itemSheet = ItemSheetTarget(sectionId: section.id, item: nil) } label: {
                        Label(t("tapMobile.menuEditor.addItem", default: "Add item"), systemImage: "plus")
                    }
                } header: {
                    HStack {
                        TextField(t("tapMobile.menuEditor.sectionNamePlaceholder", default: "Section name"), text: Binding(
                            get: { section.name }, set: { section.name = $0; dirty = true }
                        ))
                        .font(.subheadline.bold())
                        .textCase(nil)
                        Button(role: .destructive) { sectionToDelete = section } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
            }

            Section {
                Button { showNewSection = true } label: {
                    Label(t("tapMobile.menuEditor.addSection", default: "Add section"), systemImage: "plus.rectangle.on.rectangle")
                }
            }
        }
        .environment(\.editMode, .constant(.inactive))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await save(menu) }
                } label: {
                    if saving { ProgressView() } else { Text(t("mobile.common.save")) }
                }
                .disabled(!dirty || saving)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showSettings = true } label: { Label(t("tapMobile.menuEditor.settingsSectionLabel"), systemImage: "gearshape") }
                    Button { Task { await togglePublish(menu) } } label: {
                        Label(menu.isPublished ? t("tapMobile.services.unpublishButton") : t("tapMobile.services.publishButton"),
                              systemImage: menu.isPublished ? "eye.slash" : "paperplane")
                    }
                    Button(role: .destructive) { confirmDeleteMenu = true } label: {
                        Label(t("tapMobile.services.deleteMenuButton"), systemImage: "trash")
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(item: $itemSheet) { target in
            ItemEditorSheet(isFood: isFood, initial: target.item,
                            title: target.item == nil ? t("tapMobile.menuEditor.addItem", default: "Add item") : t("tapMobile.menuEditor.editItem", default: "Edit item"),
                            currency: settings.currency ?? "GBP") { saved in
                apply(saved, to: target.sectionId)
            }
        }
        .sheet(isPresented: $showSettings) {
            MenuSettingsSheet(settings: settings, isFood: isFood) { settings = $0; dirty = true }
        }
        .alert(t("tapMobile.menuEditor.addSection", default: "Add section"), isPresented: $showNewSection) {
            TextField(t("tapMobile.menuEditor.sectionNamePlaceholder", default: "Section name"), text: $newSectionName)
            Button(t("mobile.common.cancel"), role: .cancel) { newSectionName = "" }
            Button(t("mobile.common.add", default: "Add")) {
                sections.append(MenuSection(name: newSectionName.trimmed))
                newSectionName = ""
                dirty = true
            }
        }
        .confirmationDialog(
            t("tapMobile.menuEditor.deleteSectionAlertTitle"),
            isPresented: Binding(get: { sectionToDelete != nil }, set: { if !$0 { sectionToDelete = nil } }),
            titleVisibility: .visible, presenting: sectionToDelete
        ) { section in
            Button(t("mobile.common.delete"), role: .destructive) {
                sections.removeAll { $0.id == section.id }
                dirty = true
            }
        } message: { _ in Text(t("tapMobile.menuEditor.deleteSectionAlertBody")) }
        .confirmationDialog(
            t("tapMobile.menuEditor.deleteMenuAlertTitle"), isPresented: $confirmDeleteMenu, titleVisibility: .visible
        ) {
            Button(t("mobile.common.delete"), role: .destructive) { Task { await deleteMenu(menu) } }
        } message: { Text(t("tapMobile.menuEditor.deleteMenuBodyNamed", ["name": menu.name])) }
    }

    private func apply(_ item: MenuItem, to sectionId: String) {
        guard let s = sections.firstIndex(where: { $0.id == sectionId }) else { return }
        if let i = sections[s].items.firstIndex(where: { $0.id == item.id }) {
            sections[s].items[i] = item
        } else {
            sections[s].items.append(item)
        }
        dirty = true
    }

    private func save(_ current: ServiceMenu) async {
        saving = true
        defer { saving = false }
        do {
            let sectionsJSON = try JSONValue.from(sections)
            let settingsJSON = try JSONValue.from(settings)
            let newName = name
            try await store.updateMenus(api: api, session: session) { menus in
                menus.map { menu in
                    guard menu["id"]?.stringValue == menuId else { return menu }
                    var menu = menu
                    menu["name"] = .string(newName)
                    menu["sections"] = sectionsJSON
                    // Merge so settings keys unknown to the app are retained.
                    var merged = menu["settings"]?.objectValue ?? [:]
                    for (key, value) in settingsJSON.objectValue ?? [:] { merged[key] = value }
                    menu["settings"] = .object(merged)
                    menu["updatedAt"] = .string(Formatting.dayMonth())
                    return menu
                }
            }
            dirty = false
        } catch {
            errorMessage = t("tapMobile.menuEditor.errorSaveMenu")
        }
    }

    private func togglePublish(_ menu: ServiceMenu) async {
        do { try await store.togglePublish(menu.id, api: api, session: session) }
        catch { errorMessage = t("tapMobile.menuEditor.errorTogglePublish") }
    }

    private func deleteMenu(_ menu: ServiceMenu) async {
        do {
            try await store.deleteMenu(menu.id, api: api, session: session)
            dismiss()
        } catch { errorMessage = t("tapMobile.menuEditor.errorDeleteMenu") }
    }
}

private struct ItemRow: View {
    let item: MenuItem
    let isFood: Bool
    let currency: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.subheadline.weight(.medium))
                if !item.description.isEmpty {
                    Text(item.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if !isFood, item.duration > 0 {
                    Text("\(item.duration) min").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Formatting.price(item.price, code: currency)).font(.subheadline.monospacedDigit())
        }
        .opacity(item.available ? 1 : 0.5)
        .contentShape(Rectangle())
    }
}

// MARK: - Item editor sheet

private let dietaryOptions = ["Vegetarian", "Vegan", "Gluten-free", "Dairy-free", "Halal", "Kosher"]
private let allergenOptions = [
    "Celery", "Gluten", "Crustaceans", "Eggs", "Fish", "Lupin", "Milk",
    "Molluscs", "Mustard", "Nuts", "Peanuts", "Sesame", "Soybeans", "Sulphites",
]

private struct ItemEditorSheet: View {
    let isFood: Bool
    let initial: MenuItem?
    let title: String
    let currency: String
    let onSave: (MenuItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var price = ""
    @State private var duration = ""
    @State private var available = true
    @State private var dietary: Set<String> = []
    @State private var allergens: Set<String> = []
    @State private var addOns: [MenuItemAddOn] = []
    @State private var newAddOnName = ""
    @State private var newAddOnPrice = ""
    @State private var showNameRequired = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(t("tapMobile.menuEditor.itemModalNamePlaceholder"), text: $name)
                    TextField(t("tapMobile.menuEditor.itemModalDescPlaceholder"), text: $description, axis: .vertical)
                        .lineLimit(2...5)
                } header: { Text(t("tapMobile.menuEditor.itemModalNameLabel")) }

                Section {
                    LabeledContent(t("tapMobile.menuEditor.itemModalPriceLabel")) {
                        TextField("0.00", text: $price).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    if !isFood {
                        LabeledContent(t("tapMobile.menuEditor.itemModalDurationLabel")) {
                            TextField("30", text: $duration).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            Text("min").foregroundStyle(.secondary)
                        }
                    }
                    Toggle(t("tapMobile.menuEditor.itemModalAvailableLabel"), isOn: $available)
                }

                if isFood {
                    Section(t("tapMobile.menuEditor.itemModalDietaryLabel")) { chips(dietaryOptions, selection: $dietary) }
                    Section(t("tapMobile.menuEditor.itemModalAllergensLabel")) { chips(allergenOptions, selection: $allergens) }
                }

                Section(t("tapMobile.menuEditor.itemModalAddOnsLabel")) {
                    ForEach(addOns) { addOn in
                        HStack {
                            Text(addOn.name)
                            Spacer()
                            Text(Formatting.price(addOn.price, code: currency)).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { addOns.remove(atOffsets: $0) }
                    HStack {
                        TextField(t("tapMobile.menuEditor.itemModalAddOnNamePlaceholder"), text: $newAddOnName)
                        TextField("0.00", text: $newAddOnPrice).keyboardType(.decimalPad).frame(width: 70).multilineTextAlignment(.trailing)
                        Button {
                            guard let n = newAddOnName.nilIfBlank else { return }
                            addOns.append(MenuItemAddOn(name: n, price: Double(newAddOnPrice) ?? 0))
                            newAddOnName = ""; newAddOnPrice = ""
                        } label: { Image(systemName: "plus.circle.fill") }
                        .buttonStyle(.borderless)
                        .disabled(newAddOnName.nilIfBlank == nil)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.save"), action: save) }
            }
            .alert(t("tapMobile.menuEditor.itemModalRequiredLabel"), isPresented: $showNameRequired) {
                Button(t("mobile.common.close"), role: .cancel) {}
            } message: { Text(t("tapMobile.menuEditor.itemModalNameRequired")) }
            .onAppear(perform: populate)
        }
    }

    private func chips(_ options: [String], selection: Binding<Set<String>>) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(options, id: \.self) { option in
                let on = selection.wrappedValue.contains(option)
                Button {
                    if on { selection.wrappedValue.remove(option) } else { selection.wrappedValue.insert(option) }
                } label: {
                    Text(option).font(.caption.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .foregroundStyle(on ? .white : .secondary)
                        .background(on ? Theme.brandBlue : Color(uiColor: .tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    private func populate() {
        guard let initial else { return }
        name = initial.name
        description = initial.description
        price = initial.price == 0 ? "" : String(initial.price)
        duration = initial.duration == 0 ? "" : String(initial.duration)
        available = initial.available
        dietary = Set(initial.dietaryTags)
        allergens = Set(initial.allergens)
        addOns = initial.addOns ?? []
    }

    private func save() {
        guard let trimmedName = name.nilIfBlank else { showNameRequired = true; return }
        var item = initial ?? MenuItem()
        item.name = trimmedName
        item.description = description.trimmed
        item.price = Double(price) ?? 0
        item.duration = Int(duration) ?? 0
        item.available = available
        item.dietaryTags = dietaryOptions.filter(dietary.contains)
        item.allergens = allergenOptions.filter(allergens.contains)
        item.addOns = addOns.isEmpty ? nil : addOns
        onSave(item)
        dismiss()
    }
}

// MARK: - Menu settings sheet

private struct MenuSettingsSheet: View {
    let settings: MenuSettings
    let isFood: Bool
    let onSave: (MenuSettings) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = MenuSettings()
    @State private var primary = Color.black
    @State private var accent = Theme.brandBlue
    @State private var background = Color.white

    private static let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private static let currencies = ["GBP", "USD", "EUR", "AUD", "CAD", "NZD", "CHF", "SEK", "NOK", "DKK", "JPY", "AED", "INR", "ZAR"]

    var body: some View {
        NavigationStack {
            Form {
                Section(t("tapMobile.menuEditor.settingsAppearanceLabel")) {
                    TextField(t("tapMobile.menuEditor.settingsWelcomePlaceholder"), text: optional(\.welcomeText))
                    ColorPicker(t("tapMobile.menuEditor.settingsPrimaryColourLabel"), selection: $primary, supportsOpacity: false)
                    ColorPicker(t("tapMobile.menuEditor.settingsAccentColourLabel"), selection: $accent, supportsOpacity: false)
                    ColorPicker(t("tapMobile.menuEditor.settingsBackgroundLabel"), selection: $background, supportsOpacity: false)
                    TextField(t("tapMobile.menuEditor.settingsDisclaimerPlaceholder"), text: optional(\.disclaimer), axis: .vertical)
                        .lineLimit(2...5)
                }

                Section(t("tapMobile.menuEditor.settingsSectionLabel")) {
                    if isFood {
                        Toggle(t("tapMobile.menuEditor.settingsShowCalories", default: "Show calories"), isOn: flag(\.showCalories))
                    }
                    Picker(t("tapMobile.menuEditor.settingsCurrency", default: "Currency"), selection: Binding(
                        get: { draft.currency ?? "GBP" }, set: { draft.currency = $0 }
                    )) {
                        ForEach(Self.currencies, id: \.self) { Text($0).tag($0) }
                    }
                    Toggle(isOn: flag(\.photoMenu)) {
                        VStack(alignment: .leading) {
                            Text(t("tapMobile.menuEditor.settingsPhotoMenu", default: "Photo menu"))
                            Text(t("tapMobile.menuEditor.settingsPhotoMenuDesc")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle(t("tapMobile.menuEditor.settingsSchedule", default: "Schedule"), isOn: flag(\.scheduleEnabled))
                    if draft.scheduleEnabled == true {
                        FlowLayout(spacing: 8) {
                            ForEach(Self.days, id: \.self) { day in
                                let on = draft.scheduleDays?.contains(day) == true
                                Button {
                                    var days = draft.scheduleDays ?? []
                                    if on { days.removeAll { $0 == day } } else { days.append(day) }
                                    draft.scheduleDays = days
                                } label: {
                                    Text(day).font(.caption.weight(.medium))
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .foregroundStyle(on ? .white : .secondary)
                                        .background(on ? Theme.brandBlue : Color(uiColor: .tertiarySystemFill), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack {
                            TextField("09:00", text: Binding(get: { draft.scheduleStartTime ?? "09:00" }, set: { draft.scheduleStartTime = $0 }))
                            Text("–")
                            TextField("17:00", text: Binding(get: { draft.scheduleEndTime ?? "17:00" }, set: { draft.scheduleEndTime = $0 }))
                        }
                        .keyboardType(.numbersAndPunctuation)
                    }
                }
            }
            .navigationTitle(t("tapMobile.menuEditor.settingsTitle", default: t("tapMobile.menuEditor.settingsSectionLabel")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.save"), action: save) }
            }
            .onAppear {
                draft = settings
                primary = Color(hexString: settings.primaryColor) ?? Color(hex: 0x1A1A2E)
                accent = Color(hexString: settings.accentColor) ?? Theme.brandBlue
                background = Color(hexString: settings.backgroundColor) ?? .white
            }
        }
    }

    private func optional(_ keyPath: WritableKeyPath<MenuSettings, String?>) -> Binding<String> {
        Binding(get: { draft[keyPath: keyPath] ?? "" }, set: { draft[keyPath: keyPath] = $0 })
    }

    private func flag(_ keyPath: WritableKeyPath<MenuSettings, Bool?>) -> Binding<Bool> {
        Binding(get: { draft[keyPath: keyPath] ?? false }, set: { draft[keyPath: keyPath] = $0 })
    }

    private func save() {
        var result = draft
        result.welcomeText = draft.welcomeText?.trimmed
        result.disclaimer = draft.disclaimer?.trimmed
        result.currency = draft.currency ?? "GBP"
        result.primaryColor = primary.hexString
        result.accentColor = accent.hexString
        result.backgroundColor = background.hexString
        result.photoMenu = draft.photoMenu ?? false
        result.showCalories = isFood ? (draft.showCalories ?? false) : nil
        if draft.scheduleEnabled != true {
            result.scheduleDays = nil; result.scheduleStartTime = nil; result.scheduleEndTime = nil
        }
        onSave(result)
        dismiss()
    }
}
