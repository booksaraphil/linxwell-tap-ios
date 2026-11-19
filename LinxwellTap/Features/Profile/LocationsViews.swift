import SwiftUI

// MARK: - API (use-locations.ts)

private struct LocationUpdateBody: Encodable {
    var name: String
    var email: String
    var telephone: String
    var addressLine1: String
    var addressLine2: String
    var city: String
    var postcode: String
    var country: String
}

private struct LocationCreateBody: Encodable {
    var name: String
    var addressLine1: String?
    var city: String?
    var postcode: String?
    var country: String?
    var businessId: String?
}

private struct BusinessCreateBody: Encodable {
    var name: String
    var businessType: String?
}

private extension APIClient {
    func createLocation(_ body: LocationCreateBody) async throws {
        try await send("/api/locations", method: .post, body: body)
    }

    func updateLocation(id: String, _ body: LocationUpdateBody) async throws {
        try await send("/api/locations/\(id)", method: .put, body: body)
    }

    func deleteLocation(_ id: String) async throws {
        try await send("/api/locations/\(id)", method: .delete)
    }

    func createBusiness(_ body: BusinessCreateBody) async throws {
        try await send("/api/businesses", method: .post, body: body)
    }
}

// MARK: - Locations ((profile-stack)/locations.tsx)

struct LocationsView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var pageConfig

    @State private var locations: [TapLocation] = []
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var switchingId: String?
    @State private var editing: TapLocation?
    @State private var showAdd = false
    @State private var pendingDelete: TapLocation?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("tapMobile.locations.sectionLabel")).font(.caption.bold()).foregroundStyle(Theme.brandBlue)
                    Text(t("tapMobile.locations.sectionTitle")).font(.title3.bold())
                    Text(t("tapMobile.locations.sectionBody")).font(.subheadline).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            ForEach(locations) { location in
                Section { row(location) }
            }
        }
        .navigationTitle(t("tapMobile.locations.headerTitle"))
        .toolbar {
            if !session.isGuest {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(t("tapMobile.locations.addAccessibility"))
                }
            }
        }
        .overlay {
            if hasLoaded && locations.isEmpty {
                ContentUnavailableView {
                    Label(t("tapMobile.locations.emptyTitle"), systemImage: "storefront")
                } description: { Text(t("tapMobile.locations.emptyBody")) } actions: {
                    if !session.isGuest {
                        Button(t("tapMobile.locations.addFirstLocation")) { showAdd = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: loadError) { await load() }
        .refreshable { await load() }
        .task(id: session.tenantId) { await load() }
        .sheet(item: $editing) { location in
            EditLocationSheet(location: location) { body in
                try await api.updateLocation(id: location.id, body)
                await load()
            }
        }
        .sheet(isPresented: $showAdd) {
            QuickAddLocationSheet { body in
                try await api.createLocation(body)
                await load()
            }
        }
        .confirmationDialog(t("tapMobile.locations.deleteAlertTitle"),
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { location in
            Button(t("tapMobile.locations.deleteAlertConfirm"), role: .destructive) { Task { await delete(location) } }
            Button(t("tapMobile.locations.deleteAlertCancel"), role: .cancel) {}
        } message: { location in
            Text(t("tapMobile.locations.deleteAlertBody", ["name": location.name]))
        }
        .errorAlert($errorMessage)
    }

    private func row(_ location: TapLocation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                IconTile(systemImage: "storefront", size: 34)
                Text(location.name).font(.subheadline.bold()).lineLimit(1)
                if location.isCurrent {
                    StatusPill(label: t("tapMobile.locations.currentBadge"), variant: .info)
                }
            }
            let address = [location.addressLine1, location.city, location.postcode, location.countryOrDefault]
                .compactMap { $0?.nilIfBlank }.joined(separator: ", ")
            if !address.isEmpty {
                Label(address, systemImage: "mappin").font(.caption).foregroundStyle(.secondary)
            }
            if let email = location.email?.nilIfBlank {
                Label(email, systemImage: "envelope").font(.caption).foregroundStyle(.secondary)
            }
            if let phone = location.telephone?.nilIfBlank {
                Label(phone, systemImage: "phone").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if !location.isCurrent {
                    Button(switchingId == location.id ? t("tapMobile.locations.switchingButton") : t("tapMobile.locations.switchToButton")) {
                        Task { await switchTo(location) }
                    }
                    .disabled(switchingId != nil)
                    .accessibilityLabel(t("tapMobile.locations.switchAccessibility"))
                }
                Button(t("tapMobile.locations.editDetailsButton")) { editing = location }
                    .accessibilityLabel(t("tapMobile.locations.editDetailsAccessibility"))
                if !location.isCurrent {
                    Button(t("tapMobile.locations.deleteButton"), role: .destructive) { pendingDelete = location }
                        .accessibilityLabel(t("tapMobile.locations.deleteAccessibility"))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        guard session.hasTenant else { hasLoaded = true; return }
        isLoading = true
        defer { isLoading = false }
        do {
            locations = try await api.fetchLocations()
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func switchTo(_ location: TapLocation) async {
        switchingId = location.id
        defer { switchingId = nil }
        do {
            try await api.switchLocation(location.id)
            await load()
            // Location-scoped data (landing page config) changes with the current location.
            await pageConfig.load(api: api, session: session, force: true)
        } catch {
            errorMessage = t("tapMobile.locations.errorSwitch")
        }
    }

    private func delete(_ location: TapLocation) async {
        do {
            try await api.deleteLocation(location.id)
            await load()
        } catch {
            errorMessage = t("tapMobile.locations.errorDelete")
        }
    }
}

private struct EditLocationSheet: View {
    let location: TapLocation
    let onSave: (LocationUpdateBody) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var form = LocationUpdateBody(name: "", email: "", telephone: "", addressLine1: "", addressLine2: "",
                                                 city: "", postcode: "", country: "")
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                field("tapMobile.locations.fieldBusinessName", "tapMobile.locations.fieldBusinessNamePlaceholder", $form.name)
                field("tapMobile.locations.fieldEmail", "tapMobile.locations.fieldEmailPlaceholder", $form.email, keyboard: .emailAddress)
                field("tapMobile.locations.fieldTelephone", "tapMobile.locations.fieldTelephonePlaceholder", $form.telephone, keyboard: .phonePad)
                field("tapMobile.locations.fieldAddressLine1", "tapMobile.locations.fieldAddressLine1Placeholder", $form.addressLine1)
                field("tapMobile.locations.fieldAddressLine2", "tapMobile.locations.fieldAddressLine2Placeholder", $form.addressLine2)
                field("tapMobile.locations.fieldCity", "tapMobile.locations.fieldCityPlaceholder", $form.city)
                field("tapMobile.locations.fieldPostcode", "tapMobile.locations.fieldPostcodePlaceholder", $form.postcode)
                field("tapMobile.locations.fieldCountry", "tapMobile.locations.fieldCountryPlaceholder", $form.country)
            }
            .navigationTitle(t("tapMobile.locations.editModalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("tapMobile.locations.editModalCancelButton")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? t("tapMobile.locations.editModalSavingButton") : t("tapMobile.locations.editModalSaveButton")) {
                        Task { await save() }
                    }
                    .disabled(form.name.nilIfBlank == nil || isSaving)
                }
            }
            .onAppear {
                form = LocationUpdateBody(
                    name: location.name, email: location.email ?? "", telephone: location.telephone ?? "",
                    addressLine1: location.addressLine1 ?? "", addressLine2: location.addressLine2 ?? "",
                    city: location.city ?? "", postcode: location.postcode ?? "", country: location.countryOrDefault
                )
            }
            .errorAlert($errorMessage)
        }
    }

    private func field(_ label: String, _ placeholder: String, _ text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        Section(t(label)) {
            TextField(t(placeholder), text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .emailAddress ? .never : .words)
                .autocorrectionDisabled()
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        var trimmed = form
        trimmed.name = form.name.trimmed
        do {
            try await onSave(trimmed)
            dismiss()
        } catch {
            errorMessage = t("tapMobile.locations.errorSave")
        }
    }
}

/// The quick "add location" sheet on the locations screen.
private struct QuickAddLocationSheet: View {
    let onAdd: (LocationCreateBody) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var city = ""
    @State private var postcode = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(t("tapMobile.locations.addModalHint")).font(.subheadline).foregroundStyle(.secondary) }
                    .listRowBackground(Color.clear)
                Section(t("tapMobile.locations.fieldBusinessName")) {
                    TextField(t("tapMobile.locations.addFieldBusinessNamePlaceholder"), text: $name).textInputAutocapitalization(.words)
                }
                Section(t("tapMobile.locations.addFieldAddress")) {
                    TextField(t("tapMobile.locations.addFieldAddressPlaceholder"), text: $address)
                    TextField(t("tapMobile.locations.fieldCityPlaceholder"), text: $city)
                    TextField(t("tapMobile.locations.fieldPostcodePlaceholder"), text: $postcode)
                }
            }
            .navigationTitle(t("tapMobile.locations.addModalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("tapMobile.locations.addModalCancelButton")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? t("tapMobile.locations.addModalCreatingButton") : t("tapMobile.locations.addModalCreateButton")) {
                        Task { await add() }
                    }
                    .disabled(name.nilIfBlank == nil || isSaving)
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func add() async {
        guard let trimmedName = name.nilIfBlank else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await onAdd(LocationCreateBody(name: trimmedName, addressLine1: address.trimmed, city: city.trimmed, postcode: postcode.trimmed))
            dismiss()
        } catch {
            errorMessage = t("tapMobile.locations.errorCreate")
        }
    }
}

// MARK: - Add location / business ((profile-stack)/add-location.tsx)

struct AddLocationView: View {
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    private enum Choice { case location, business }
    private enum Step { case choose, locationForm, businessForm }

    @State private var step: Step = .choose
    @State private var choice: Choice?
    @State private var locations: [TapLocation] = []
    @State private var locName = ""
    @State private var locAddress = ""
    @State private var locCity = ""
    @State private var locPostcode = ""
    @State private var bizName = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    /// The first business the tenant has (RN adds new locations to it).
    private var targetBusiness: (id: String?, name: String) {
        let first = locations.first
        return (first?.businessId?.nilIfBlank, first?.businessName ?? t("tapMobile.profile.myBusinessTitle"))
    }

    var body: some View {
        Form {
            switch step {
            case .choose: chooseStep
            case .locationForm: locationForm
            case .businessForm: businessForm
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(step != .choose)
        .toolbar {
            if step != .choose {
                ToolbarItem(placement: .cancellationAction) {
                    Button { withAnimation { step = .choose } } label: { Image(systemName: "chevron.backward") }
                        .accessibilityLabel(t("mobile.common.goBack"))
                }
            }
        }
        .task { locations = (try? await api.fetchLocations()) ?? [] }
        .errorAlert($errorMessage)
    }

    private var title: String {
        switch step {
        case .choose: t("tapMobile.locationSwitcher.addLocationLabel")
        case .locationForm: t("tapMobile.locationSwitcher.newLocationTitle")
        case .businessForm: t("tapMobile.locationSwitcher.newBusinessTitle")
        }
    }

    @ViewBuilder
    private var chooseStep: some View {
        Section {
            choiceRow(.location, "mappin.and.ellipse", "tapMobile.locationSwitcher.aNewLocation", "tapMobile.locationSwitcher.aNewLocationDesc")
            choiceRow(.business, "storefront", "tapMobile.locationSwitcher.separateBusiness", "tapMobile.locationSwitcher.separateBusinessDesc")
        } header: {
            Text(t("tapMobile.locationSwitcher.whatAreYouAdding")).font(.title3.bold()).foregroundStyle(.primary).textCase(nil)
        }
        Section {
            Button(t("tapMobile.locationSwitcher.continue")) {
                withAnimation { step = choice == .business ? .businessForm : .locationForm }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(choice == nil)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private func choiceRow(_ value: Choice, _ icon: String, _ title: String, _ desc: String) -> some View {
        Button { choice = value } label: {
            HStack(spacing: 12) {
                IconTile(systemImage: icon, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t(title)).font(.subheadline.bold()).foregroundStyle(.primary)
                    Text(t(desc)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: choice == value ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(choice == value ? Theme.brandBlue : .secondary)
            }
        }
        .accessibilityAddTraits(choice == value ? .isSelected : [])
    }

    @ViewBuilder
    private var locationForm: some View {
        if !locations.isEmpty {
            Section { LabeledContent(t("tapMobile.locationSwitcher.addItTo"), value: targetBusiness.name) }
        }
        Section(t("tapMobile.locationSwitcher.locationName")) {
            TextField(t("tapMobile.locationSwitcher.locationNamePlaceholder"), text: $locName)
                .onChange(of: locName) { _, v in if v.count > 80 { locName = String(v.prefix(80)) } }
        }
        Section(t("tapMobile.locationSwitcher.address")) {
            TextField(t("tapMobile.locationSwitcher.addressPlaceholder"), text: $locAddress)
            TextField(t("tapMobile.locationSwitcher.city"), text: $locCity)
            TextField(t("tapMobile.locationSwitcher.postcode"), text: $locPostcode)
        }
        Section {
            Button(isSaving ? t("tapMobile.locationSwitcher.creating") : t("tapMobile.locationSwitcher.addLocationBtn")) {
                Task { await createLocation() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(locName.nilIfBlank == nil || isSaving)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    @ViewBuilder
    private var businessForm: some View {
        Section {
            TextField(t("tapMobile.locationSwitcher.businessNamePlaceholder"), text: $bizName)
        } header: {
            Text(t("tapMobile.locationSwitcher.businessName"))
        } footer: {
            Text(t("tapMobile.locationSwitcher.newBusinessDesc"))
        }
        Section {
            Button(isSaving ? t("tapMobile.locationSwitcher.creating") : t("tapMobile.locationSwitcher.createBusiness")) {
                Task { await createBusiness() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(bizName.nilIfBlank == nil || isSaving)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private func createLocation() async {
        guard let name = locName.nilIfBlank else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await api.createLocation(LocationCreateBody(
                name: name, addressLine1: locAddress.nilIfBlank, city: locCity.nilIfBlank,
                postcode: locPostcode.nilIfBlank, country: "United Kingdom", businessId: targetBusiness.id
            ))
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? t("tapMobile.locationSwitcher.addError")
        }
    }

    private func createBusiness() async {
        guard let name = bizName.nilIfBlank else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await api.createBusiness(BusinessCreateBody(name: name))
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? t("tapMobile.locationSwitcher.addError")
        }
    }
}
