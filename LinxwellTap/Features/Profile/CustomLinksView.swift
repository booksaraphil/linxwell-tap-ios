import SwiftUI

// MARK: - Custom links ((profile-stack)/experiences/links.tsx)

/// SF Symbol for each icon the live page can draw (lucide names, stored in `metadata.iconName`).
let linkIcons: [String: String] = [
    "Calendar": "calendar", "Ticket": "ticket", "Music": "music.note", "Clock": "clock",
    "UtensilsCrossed": "fork.knife", "Coffee": "cup.and.saucer",
    "ShoppingCart": "cart", "Truck": "truck.box", "Gift": "gift", "Tag": "tag",
    "Globe": "globe", "MapPin": "mappin", "Phone": "phone", "Mail": "envelope", "Info": "info.circle", "Building2": "building.2",
    "Star": "star", "Heart": "heart", "Camera": "camera", "Link2": "link",
]

private let linkIconCategories: [(key: String, icons: [String])] = [
    ("tapMobile.customLinks.categoryBookings", ["Calendar", "Ticket", "Music", "Clock"]),
    ("tapMobile.customLinks.categoryFood", ["UtensilsCrossed", "Coffee"]),
    ("tapMobile.customLinks.categoryShop", ["ShoppingCart", "Truck", "Gift", "Tag"]),
    ("tapMobile.customLinks.categoryInfo", ["Globe", "MapPin", "Phone", "Mail", "Info", "Building2"]),
    ("tapMobile.customLinks.categoryOther", ["Star", "Heart", "Camera", "Link2"]),
]

private func symbol(_ iconName: String) -> String { linkIcons[iconName] ?? "link" }

private struct LinkItem: Identifiable, Equatable {
    let id: String
    var action: PageConfigAction

    init(_ action: PageConfigAction) {
        id = action.id.nilIfBlank ?? UUID().uuidString
        self.action = action
    }

    static var new: LinkItem {
        LinkItem(PageConfigAction(id: "", actionType: "custom_link", label: "", url: nil, sortOrder: 0, isEnabled: true, icon: nil, metadata: nil))
    }

    var isNew: Bool { action.id.isEmpty }
    var title: String { action.label.nilIfBlank ?? t("tapMobile.customLinks.linkUntitled") }
    var iconName: String {
        action.metadata?["iconName"]?.stringValue ?? CustomLinkStyle.automaticIcon(for: action.label)
    }
}

struct ExperienceLinksView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store

    @State private var links: [LinkItem] = []
    @State private var editMode = EditMode.inactive
    @State private var editing: LinkItem?
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if store.response == nil {
                ProgressView().controlSize(.large)
            } else if links.isEmpty {
                empty
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.backgroundPrimary)
        .navigationTitle(t("tapMobile.customLinks.headerTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !links.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { editButton }
            }
        }
        .onChange(of: store.experience?.id, initial: true) { _, _ in syncFromStore() }
        .sheet(item: $editing) { link in
            LinkEditorSheet(link: link) { saved in
                var updated = links
                if let index = updated.firstIndex(where: { $0.id == saved.id }) { updated[index] = saved } else { updated.append(saved) }
                try await persist(updated)
            }
        }
        .errorAlert($errorMessage)
    }

    // MARK: Parts

    @ViewBuilder
    private var editButton: some View {
        if editMode.isEditing {
            Button { withAnimation { editMode = .inactive } } label: { Image(systemName: "checkmark") }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .tint(Theme.brandBlue)
                .accessibilityLabel(t("mobile.common.done"))
        } else {
            Button(t("tapMobile.customLinks.editButton")) { withAnimation { editMode = .active } }
                .tint(Theme.brandBlue)
        }
    }

    private var empty: some View {
        VStack(spacing: 16) {
            Image(systemName: "link").font(.system(size: 50, weight: .medium)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(t("tapMobile.customLinks.emptyTitle")).font(.headline)
            Text(t("tapMobile.customLinks.emptyBody")).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { editing = .new } label: {
                Label(t("tapMobile.customLinks.addLinkButton"), systemImage: "plus.circle.fill")
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Theme.brandBlue)
        }
        .padding(32)
    }

    private var list: some View {
        List {
            Section {
                ForEach(links) { link in row(link) }
                    .onDelete { offsets in
                        var updated = links
                        updated.remove(atOffsets: offsets)
                        apply(updated, error: "tapMobile.customLinks.errorDelete")
                    }
                    .onMove { from, to in
                        var updated = links
                        updated.move(fromOffsets: from, toOffset: to)
                        apply(updated, error: "tapMobile.customLinks.errorUpdate")
                    }
            } footer: {
                if links.filter(\.action.isEnabled).count > 1 {
                    Text(t("tapMobile.customLinks.onlyFirstShows",
                           default: "Your landing page shows one custom link: the first one that's switched on. Tap Edit to change the order."))
                }
            }
            Section {
                Button { editing = .new } label: {
                    Label(t("tapMobile.customLinks.addLinkButton"), systemImage: "plus.circle.fill")
                }
                .tint(Theme.brandBlue)
            }
        }
        .environment(\.editMode, $editMode)
        .disabled(isSaving)
    }

    private func row(_ link: LinkItem) -> some View {
        HStack(spacing: 14) {
            Button { editing = link } label: {
                HStack(spacing: 14) {
                    Image(systemName: symbol(link.iconName)).font(.title3).foregroundStyle(Theme.brandBlue).frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(link.title).foregroundStyle(Theme.textPrimary)
                        Text(link.action.url?.nilIfBlank ?? t("tapMobile.customLinks.linkNoUrl"))
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(t("tapMobile.customLinks.editLinkA11y"))
            if !editMode.isEditing {
                Toggle(link.title, isOn: Binding(get: { link.action.isEnabled }, set: { setEnabled($0, link) }))
                    .labelsHidden()
                    .tint(Theme.brandBlue)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: Data

    private func syncFromStore() {
        links = LandingPage.sorted(store.actions).filter { PageLinks.customTypes.contains($0.actionType) }.map(LinkItem.init)
        if links.isEmpty { editMode = .inactive }
    }

    private func setEnabled(_ isEnabled: Bool, _ link: LinkItem) {
        guard let index = links.firstIndex(where: { $0.id == link.id }) else { return }
        var updated = links
        updated[index].action.isEnabled = isEnabled
        apply(updated, error: "tapMobile.customLinks.errorUpdate")
    }

    private func apply(_ updated: [LinkItem], error key: String) {
        Task {
            do { try await persist(updated) } catch { errorMessage = PageSaveError.message(for: error, otherwise: key) }
        }
    }

    /// Shows the change at once and puts the saved links back if it fails.
    private func persist(_ updated: [LinkItem]) async throws {
        guard !isSaving else { return }
        isSaving = true
        links = updated
        defer {
            syncFromStore()
            isSaving = false
        }
        try await store.saveActions(PageLinks.replacingCustomLinks(with: updated.map(\.action), in: store.actions), api: api, session: session)
    }
}

// MARK: - Editor

private struct LinkEditorSheet: View {
    let link: LinkItem
    let onSave: (LinkItem) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var url: String
    @State private var style: CustomLinkStyle
    @State private var isChoosingIcon = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(link: LinkItem, onSave: @escaping (LinkItem) async throws -> Void) {
        self.link = link
        self.onSave = onSave
        _url = State(initialValue: link.action.url ?? "")
        _style = State(initialValue: link.isNew ? CustomLinkStyle()
            : CustomLinkStyle(label: link.action.label, iconName: link.action.metadata?["iconName"]?.stringValue))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(t("tapMobile.customLinks.editorUrlLabel")) {
                    TextField(t("tapMobile.customLinks.editorUrlPlaceholder"), text: $url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section {
                    HStack(spacing: 14) {
                        Button { isChoosingIcon = true } label: { IconTile(systemImage: symbol(style.iconName), size: 40) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(t("tapMobile.customLinks.iconPickerTitle"))
                        Picker(t("tapMobile.customLinks.presetLabel", default: "Preset"), selection: $style.preset) {
                            Label(t("tapMobile.customLinks.noPreset", default: "No preset"), systemImage: symbol(CustomLinkStyle.automaticIcon(for: nil)))
                                .tag(String?.none)
                            ForEach(CustomLinkStyle.presets, id: \.value) { preset in
                                Label(t(preset.key), systemImage: symbol(preset.icon)).tag(String?.some(preset.value))
                            }
                        }
                        .tint(Theme.brandBlue)
                    }
                    TextField(t("tapMobile.customLinks.editorCustomPlaceholder"), text: $style.text)
                        .onChange(of: style.text) { _, text in style.text = String(text.prefix(CustomLinkStyle.maxTextLength)) }
                } header: {
                    Text(t("tapMobile.customLinks.editorLabelLabel"))
                } footer: {
                    Text(t("tapMobile.customLinks.customTextHint", default: "Custom text replaces the preset's text on the button."))
                }
                Section {
                    Button { Task { await save() } } label: {
                        Group {
                            if isSaving { ProgressView() } else {
                                Text(t(link.isNew ? "tapMobile.customLinks.addLinkButton" : "tapMobile.customLinks.editorSaveButton")).fontWeight(.semibold)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .tint(Theme.brandBlue)
                    .disabled(url.nilIfBlank == nil || style.label == nil || isSaving)
                }
            }
            .navigationTitle(link.isNew ? t("tapMobile.customLinks.addLinkButton") : link.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } } }
            .sheet(isPresented: $isChoosingIcon) { IconPickerSheet(icon: $style.icon, automaticIcon: style.automaticIcon) }
            .interactiveDismissDisabled(isSaving)
            .errorAlert($errorMessage)
        }
    }

    private func save() async {
        guard let label = style.label else { return }
        var saved = link
        do {
            saved.action.url = url == link.action.url ? url : try PageLinks.address(url, for: link.action.actionType)
        } catch {
            errorMessage = (error as? PageLinks.Problem) == .notSecure
                ? t("tapMobile.customLinks.errorNotSecure", default: "The link has to start with https://")
                : t("tapMobile.customLinks.errorInvalidUrl", default: "That doesn't look like a web address. Try something like www.example.com/book")
            return
        }
        saved.action.label = label
        var metadata = saved.action.metadata?.objectValue ?? [:]
        metadata["iconName"] = .string(style.iconName)
        saved.action.metadata = .object(metadata)
        isSaving = true
        defer { isSaving = false }
        do {
            try await onSave(saved)
            dismiss()
        } catch {
            errorMessage = PageSaveError.message(for: error, otherwise: "tapMobile.customLinks.errorSave")
        }
    }
}

private struct IconPickerSheet: View {
    @Binding var icon: String?
    let automaticIcon: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Button { choose(nil) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: symbol(automaticIcon))
                            Text(t("tapMobile.customLinks.iconAutomatic", default: "Automatic"))
                            Spacer()
                            if icon == nil { Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .green) }
                        }
                        .foregroundStyle(icon == nil ? .white : Theme.brandBlue)
                        .padding(16)
                        .background(icon == nil ? Theme.brandBlue : Theme.brandBlue.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(icon == nil ? .isSelected : [])

                    ForEach(linkIconCategories, id: \.key) { category in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(t(category.key)).font(.subheadline.weight(.medium)).textCase(.uppercase).foregroundStyle(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 50, maximum: 60), spacing: 10)], alignment: .leading, spacing: 10) {
                                ForEach(category.icons, id: \.self, content: tile)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle(t("tapMobile.customLinks.iconPickerTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } } }
        }
    }

    private func tile(_ name: String) -> some View {
        let isSelected = icon == name
        return Button { choose(name) } label: {
            Image(systemName: symbol(name))
                .font(.title3)
                .foregroundStyle(isSelected ? .white : Theme.brandBlue)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(isSelected ? Theme.brandBlue : Theme.brandBlue.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func choose(_ name: String?) {
        icon = name
        dismiss()
    }
}
