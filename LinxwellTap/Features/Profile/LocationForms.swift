import SwiftUI

// MARK: - Edit

struct EditLocationSheet: View {
    let location: TapLocation

    @Environment(LocationStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var form: LocationDetails
    @State private var isSaving = false
    @State private var errorMessage: String?

    private static let maxName = 100
    private static let timezones = TimeZone.knownTimeZoneIdentifiers

    init(location: TapLocation) {
        self.location = location
        _form = State(initialValue: LocationDetails(location))
    }

    private var hasChanges: Bool { form != LocationDetails(location) }

    var body: some View {
        NavigationStack {
            Form {
                Section(t("tapMobile.locationSwitcher.locationName")) {
                    TextField(t("tapMobile.locationSwitcher.locationNamePlaceholder"), text: $form.name.limited(to: Self.maxName))
                        .textInputAutocapitalization(.words)
                }
                Section {
                    field("tapMobile.locations.fieldEmail", $form.email)
                        .keyboardType(.emailAddress).textContentType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    field("tapMobile.locations.fieldTelephone", $form.telephone)
                        .keyboardType(.phonePad).textContentType(.telephoneNumber)
                }
                Section(t("tapMobile.locationSwitcher.address")) {
                    field("tapMobile.locations.fieldAddressLine1", $form.addressLine1).textContentType(.streetAddressLine1)
                    field("tapMobile.locations.fieldAddressLine2", $form.addressLine2).textContentType(.streetAddressLine2)
                    field("tapMobile.locations.fieldCity", $form.city).textContentType(.addressCity)
                    field("tapMobile.locations.fieldPostcode", $form.postcode)
                        .textContentType(.postalCode).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    field("tapMobile.locations.fieldCountry", $form.country).textContentType(.countryName)
                }
                Section {
                    Picker(t("tapMobile.myBusiness.timezone", default: "Time zone"), selection: $form.timezone) {
                        if !Self.timezones.contains(form.timezone) { Text(form.timezone).tag(form.timezone) }
                        ForEach(Self.timezones, id: \.self) {
                            Text($0.replacingOccurrences(of: "_", with: " ")).tag($0)
                        }
                    }
                    .pickerStyle(.navigationLink)
                } footer: {
                    Text(t("tapMobile.myBusiness.timezoneHint",
                           default: "Controls when automated emails are sent to your customers."))
                }
            }
            .navigationTitle(t("tapMobile.locations.editModalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if isSaving { ProgressView() } else { Text(t("mobile.common.save")) }
                    }
                    .disabled(form.name.nilIfBlank == nil || !hasChanges || isSaving)
                }
            }
            .interactiveDismissDisabled(hasChanges || isSaving)
            .errorAlert($errorMessage)
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        TextField(t(label), text: text)
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.update(location, with: LocationUpdateBody(form, from: LocationDetails(location)))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Add

/// Adds a location to a business, or a separate business with its first location.
struct AddLocationSheet: View {
    /// Preselected in the business picker.
    let businessId: String?

    @Environment(LocationStore.self) private var store
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    private enum Kind { case location, business }
    private static let maxLocationName = 100
    private static let maxBusinessName = 80

    @State private var kind = Kind.location
    @State private var selectedBusinessId: String?
    @State private var name = ""
    @State private var address = ""
    @State private var city = ""
    @State private var postcode = ""
    @State private var businessType: String?
    @State private var isSaving = false
    @State private var showSignIn = false
    @State private var errorMessage: String?

    init(businessId: String?) {
        self.businessId = businessId
        _selectedBusinessId = State(initialValue: businessId)
    }

    private var canSave: Bool {
        guard !isSaving, let name = name.nilIfBlank else { return false }
        return kind == .location || (businessType != nil && name.count <= Self.maxBusinessName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    choice(.location, "mappin.and.ellipse", t("tapMobile.locationSwitcher.aNewLocation"),
                           t("tapMobile.myBusiness.newLocationDesc",
                             default: "Another branch of one of your businesses, with its own page, menu, Wi-Fi and feedback."))
                    choice(.business, "storefront", t("tapMobile.locationSwitcher.separateBusiness"),
                           t("tapMobile.locationSwitcher.separateBusinessDesc"))
                }
                switch kind {
                case .location: locationFields
                case .business: businessFields
                }
            }
            .navigationTitle(t("tapMobile.locationSwitcher.whatAreYouAdding"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if isSaving { ProgressView() } else { Text(t("mobile.common.save")) }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isSaving || name.nilIfBlank != nil)
            .sheet(isPresented: $showSignIn) { GuestSignInSheet() }
            .errorAlert($errorMessage)
        }
        .onAppear {
            if selectedBusinessId == nil { selectedBusinessId = store.currentGroup?.businessId ?? store.groups.first?.businessId }
        }
        // Signing in replaces the guest's workspace, so this form no longer applies.
        .onChange(of: session.generation) { dismiss() }
    }

    private func choice(_ value: Kind, _ icon: String, _ title: String, _ description: String) -> some View {
        Button {
            if value == .business && session.isGuest { showSignIn = true } else { kind = value }
        } label: {
            HStack(spacing: 12) {
                IconTile(systemImage: icon, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.bold()).foregroundStyle(.primary)
                    Text(description).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: kind == value ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(kind == value ? Theme.brandBlue : .secondary)
            }
        }
        .accessibilityAddTraits(kind == value ? .isSelected : [])
    }

    @ViewBuilder
    private var locationFields: some View {
        let groups = store.groups.filter { $0.businessId != nil }
        if groups.count > 1 {
            Section {
                Picker(t("tapMobile.locationSwitcher.addItTo"), selection: $selectedBusinessId) {
                    ForEach(groups) { Text($0.name).tag($0.businessId) }
                }
            }
        }
        Section(t("tapMobile.locationSwitcher.locationName")) {
            TextField(t("tapMobile.locationSwitcher.locationNamePlaceholder"), text: $name.limited(to: Self.maxLocationName))
                .textInputAutocapitalization(.words)
        }
        Section {
            TextField(t("tapMobile.locationSwitcher.addressPlaceholder"), text: $address.limited(to: 200))
                .textContentType(.streetAddressLine1)
            TextField(t("tapMobile.locationSwitcher.city"), text: $city.limited(to: 200)).textContentType(.addressCity)
            TextField(t("tapMobile.locationSwitcher.postcode"), text: $postcode.limited(to: 200))
                .textContentType(.postalCode).textInputAutocapitalization(.characters).autocorrectionDisabled()
        } header: {
            Text(t("tapMobile.locationSwitcher.address"))
        } footer: {
            Text(previewNote)
        }
    }

    @ViewBuilder
    private var businessFields: some View {
        Section {
            Picker(t("tapMobile.myBusiness.businessType", default: "Type of business"), selection: $businessType) {
                Text(t("tapMobile.myBusiness.chooseType", default: "Choose")).tag(String?.none)
                ForEach(BusinessCreateBody.types, id: \.self) { Text($0).tag(Optional($0)) }
            }
        }
        Section {
            TextField(t("tapMobile.locationSwitcher.businessNamePlaceholder"), text: $name.limited(to: Self.maxBusinessName))
                .textInputAutocapitalization(.words)
        } header: {
            Text(t("tapMobile.locationSwitcher.businessName"))
        } footer: {
            HStack(alignment: .top) {
                Text(previewNote)
                Spacer()
                Text("\(name.count)/\(Self.maxBusinessName)").monospacedDigit()
            }
        }
    }

    private var previewNote: String {
        t("tapMobile.myBusiness.startsAsPreview", default: "Its page starts as a preview. Customers can't see it until it goes live.")
    }

    private func save() async {
        guard let name = name.nilIfBlank else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            switch kind {
            case .location:
                router.createdLocationId = try await store.addLocation(LocationCreateBody(
                    name: name, businessId: selectedBusinessId, addressLine1: address.nilIfBlank,
                    city: city.nilIfBlank, postcode: postcode.nilIfBlank
                ))
            case .business:
                guard let businessType else { return }
                router.createdLocationId = try await store.addBusiness(BusinessCreateBody(name: name, businessType: businessType))
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private extension Binding where Value == String {
    /// Drops anything typed past the server's limit.
    func limited(to length: Int) -> Binding<String> {
        Binding(get: { wrappedValue }, set: { wrappedValue = String($0.prefix(length)) })
    }
}
