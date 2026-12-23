import SwiftUI
import PhotosUI
import Charts

// MARK: - Dashboard (loyalty/index.tsx)

struct LoyaltyDashboardView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    @State private var programme: LoyaltyProgramme?
    @State private var stats: LoyaltyInsightsStats?
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var isPublishing = false
    @State private var showHowItWorks = false
    @State private var showPublished = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let programme, programme.isActive {
                publishedDashboard(programme)
            } else {
                setupView
            }
        }
        .navigationTitle(t("tapMobile.loyalty.headerTitle"))
        .businessSwitcher()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showHowItWorks = true } label: { Image(systemName: "lightbulb") }
                    .accessibilityLabel(t("tapMobile.loyalty.howItWorksModalTitle"))
            }
        }
        .sheet(isPresented: $showHowItWorks) {
            HowItWorksSheet(
                titleKey: "tapMobile.loyalty.howItWorksModalTitle",
                subtitleKey: "tapMobile.loyalty.howItWorksModalSubtitle",
                stepPrefix: "tapMobile.loyalty.howItWorksStep",
                icons: ["wave.3.right", "location", "qrcode.viewfinder", "star", "clock", "chart.bar"]
            )
        }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: loadError) { await load() }
        .refreshable { await load() }
        .task(id: session.tenantId) { await load() }
        .onChange(of: router.loyaltyPath) { old, new in
            // Returning to the dashboard (e.g. after saving the stamp card) → refresh.
            if new.isEmpty && !old.isEmpty { Task { await load() } }
        }
        .alert(t("tapMobile.loyalty.publishedAlertTitle"), isPresented: $showPublished) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(t("tapMobile.loyalty.publishedAlertBody")) }
        .errorAlert($errorMessage)
    }

    // Unpublished / not set up
    private var setupView: some View {
        let hasProgramme = programme != nil
        return List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("tapMobile.loyalty.sectionLabel")).font(.caption.bold()).foregroundStyle(Theme.brandBlue)
                    Text(hasProgramme ? t("tapMobile.loyalty.unpublishedTitle") : t("tapMobile.loyalty.setupTitle")).font(.title3.bold())
                    Text(hasProgramme ? t("tapMobile.loyalty.unpublishedBody") : t("tapMobile.loyalty.setupBody"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }

            if let programme {
                Section {
                    Button {
                        Task { await publish(programme) }
                    } label: {
                        if isPublishing { ProgressView().tint(.white) }
                        else { Label(t("tapMobile.loyalty.publishButton"), systemImage: "paperplane") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isPublishing)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel(t("tapMobile.loyalty.publishAccessibility"))

                    NavigationLink(value: LoyaltyRoute.stampCard) {
                        Label(t("tapMobile.loyalty.editSettingsButton"), systemImage: "gearshape")
                    }
                }
            } else {
                Section {
                    optionCard(icon: "envelope", title: "tapMobile.loyalty.engagementTitle",
                               desc: "tapMobile.loyalty.engagementDesc", button: "tapMobile.loyalty.engagementButton",
                               prominent: true, route: .rewards)
                    optionCard(icon: "creditcard", title: "tapMobile.loyalty.stampCardTitle",
                               desc: "tapMobile.loyalty.stampCardDesc", button: "tapMobile.loyalty.stampCardButton",
                               prominent: false, route: .stampCard)
                } footer: {
                    Text(t("tapMobile.loyalty.stampCardNote"))
                }
            }
        }
    }

    private func optionCard(icon: String, title: String, desc: String, button: String, prominent: Bool, route: LoyaltyRoute) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            IconTile(systemImage: icon, size: 36)
            Text(t(title)).font(.headline)
            Text(t(desc)).font(.subheadline).foregroundStyle(.secondary)
            Group {
                if prominent {
                    Button(t(button)) { router.loyaltyPath.append(route) }.buttonStyle(.borderedProminent)
                } else {
                    Button(t(button)) { router.loyaltyPath.append(route) }.buttonStyle(.bordered)
                }
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 6)
    }

    // Published
    private func publishedDashboard(_ programme: LoyaltyProgramme) -> some View {
        List {
            if let reward = programme.reward, let name = reward.rewardName {
                Section {
                    Text("\(name) after \(reward.visitsRequired ?? 10) stamps")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }

            Section {
                Button { router.isScannerPresented = true } label: {
                    Label(t("tapMobile.loyalty.stampButton"), systemImage: "qrcode.viewfinder")
                }
                .buttonStyle(PrimaryButtonStyle())
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .accessibilityLabel(t("tapMobile.loyalty.stampAccessibility"))
            }

            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    statLink(t("tapMobile.loyalty.statsEnrolled"), stats?.activePassHolders, "person.2", .customers)
                    statLink(t("tapMobile.loyalty.statsStampsThisWeek"), stats?.stampsGiven, "star", .insights)
                    statLink(t("tapMobile.loyalty.statsRewardsThisWeek"), stats?.rewardsRedeemed, "gift", .insights)
                    statLink(t("tapMobile.loyalty.statsNewThisWeek"), stats?.newCustomers, "person.badge.plus", .customers)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                NavigationLink(value: LoyaltyRoute.insights) { Label(t("tapMobile.loyalty.navViewAnalytics"), systemImage: "chart.bar") }
                NavigationLink(value: LoyaltyRoute.customers) { Label(t("tapMobile.loyalty.navViewCustomers"), systemImage: "person.2") }
                NavigationLink(value: LoyaltyRoute.automations) { Label(t("tapMobile.loyalty.navAutomations"), systemImage: "sparkles") }
                Button { router.openProfile(.devices) } label: {
                    Label(t("tapMobile.loyalty.navScannerDevices"), systemImage: "wave.3.right")
                }
                .foregroundStyle(.primary)
                NavigationLink(value: LoyaltyRoute.stampCard) { Label(t("tapMobile.loyalty.navEditProgram"), systemImage: "gearshape") }
            }
        }
    }

    private func statLink(_ title: String, _ value: Int?, _ icon: String, _ route: LoyaltyRoute) -> some View {
        Button { router.loyaltyPath.append(route) } label: {
            MetricCard(title: title, value: "\(value ?? 0)", systemImage: icon, color: Theme.loyaltyAccent)
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        guard session.hasTenant else {
            programme = nil
            hasLoaded = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            async let programmeTask = api.loyaltyProgramme()
            async let insightsTask = try? api.loyaltyInsights(period: "28d")
            programme = try await programmeTask
            stats = await insightsTask?.stats
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func publish(_ programme: LoyaltyProgramme) async {
        isPublishing = true
        defer { isPublishing = false }
        do {
            try await api.saveLoyaltyProgramme(ProgrammeSaveBody(programme, isActive: true))
            await load()
            showPublished = true
        } catch {
            errorMessage = t("tapMobile.loyalty.errorPublishBody")
        }
    }
}

/// Reusable "how it works" sheet with numbered `…StepNTitle` / `…StepNDesc` keys.
struct HowItWorksSheet: View {
    let titleKey: String
    let subtitleKey: String
    let stepPrefix: String
    let icons: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Text(t(subtitleKey)).foregroundStyle(.secondary).listRowBackground(Color.clear)
                ForEach(Array(icons.enumerated()), id: \.offset) { index, icon in
                    HStack(alignment: .top, spacing: 12) {
                        IconTile(systemImage: icon, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("\(stepPrefix)\(index + 1)Title")).font(.subheadline.bold())
                            Text(t("\(stepPrefix)\(index + 1)Desc")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .navigationTitle(t(titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.done")) { dismiss() } } }
        }
    }
}

// MARK: - Customers (loyalty/customers.tsx)

struct LoyaltyCustomersView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session

    @State private var search = ""
    @State private var offersOnly = false
    @State private var customers: [LoyaltyCustomer] = []
    @State private var total = 0
    @State private var maxVisits = 10
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?

    var body: some View {
        List {
            Section {
                Toggle(t("tapMobile.loyaltyCustomers.offersOnlyLabel"), isOn: $offersOnly)
            } footer: {
                Text(t("tapMobile.loyaltyCustomers.enrolledCount", ["count": total]))
            }

            ForEach(customers) { customer in
                NavigationLink(value: LoyaltyRoute.customerDetail(LoyaltyCustomerSummary(customer, maxVisits: maxVisits))) {
                    CustomerRow(customer: customer)
                }
            }
        }
        .navigationTitle(t("tapMobile.loyaltyCustomers.headerTitle"))
        .searchable(text: $search, prompt: t("tapMobile.loyaltyCustomers.searchPlaceholder"))
        .textInputAutocapitalization(.never)
        .overlay {
            if hasLoaded && customers.isEmpty {
                ContentUnavailableView {
                    Label(t("tapMobile.loyaltyCustomers.emptyTitle"), systemImage: "person.2")
                } description: { Text(t("tapMobile.loyaltyCustomers.emptyBody")) }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink(value: LoyaltyRoute.customerSettings) { Image(systemName: "gearshape") }
                    .accessibilityLabel(t("tapMobile.customerDetail.settingsA11y"))
                ShareLink(item: csvFile, preview: SharePreview("loyalty-customers.csv")) {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(customers.isEmpty)
                .accessibilityLabel(t("tapMobile.loyaltyCustomers.exportA11y"))
            }
        }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: loadError) { await load() }
        .refreshable { await load() }
        // Debounced search, like the RN 350 ms timeout.
        .task(id: "\(search)|\(offersOnly)|\(session.tenantId ?? "")") {
            if hasLoaded { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    private func load() async {
        guard session.hasTenant else { hasLoaded = true; return }
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await api.loyaltyCustomers(search: search, offersOnly: offersOnly)
            customers = response.customers
            total = response.total ?? response.customers.count
            maxVisits = response.maxVisits ?? 10
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// CSV export (shared as a file rather than RN's plain-text message).
    private var csvFile: CSVExport {
        let header = ["First Name", "Last Name", "Email", "Phone", "Visits", "Status", "Marketing Opt-in", "Joined"]
        let rows = customers.map { c -> [String] in
            [
                c.customers?.firstName ?? c.displayFirstName,
                c.customers?.lastName ?? "",
                c.customers?.email ?? c.displayEmail,
                c.customers?.phone ?? "",
                String(c.visitCount ?? 0),
                c.status ?? "",
                (c.customers?.marketingOptIn ?? c.marketingOptIn ?? false) ? "Yes" : "No",
                Formatting.date(from: c.joinedAt ?? c.createdAt).map { $0.formatted(date: .numeric, time: .omitted) } ?? "",
            ]
        }
        let csv = ([header] + rows)
            .map { $0.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ",") }
            .joined(separator: "\n")
        return CSVExport(text: csv)
    }
}

/// Transferable CSV so ShareLink hands other apps a real `.csv` file.
struct CSVExport: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName("loyalty-customers-\(Date.now.formatted(.iso8601.year().month().day())).csv")
    }
}

private struct CustomerRow: View {
    let customer: LoyaltyCustomer

    private var statusVariant: StatusVariant {
        switch customer.status {
        case "active": .success
        case "expired": .error
        default: .neutral
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            InitialsAvatar(name: customer.displayFirstName.isEmpty ? customer.displayEmail : customer.displayFirstName, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(customer.displayName.isEmpty ? customer.displayEmail : customer.displayName).font(.subheadline.weight(.medium))
                if !customer.displayName.isEmpty {
                    Text(customer.displayEmail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(t("tapMobile.loyaltyCustomers.visitCount", ["count": customer.visitCount ?? 0]))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if let status = customer.status { StatusPill(label: status, variant: statusVariant) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Customer detail (loyalty/customer-detail.tsx)

struct LoyaltyCustomerDetailView: View {
    let customer: LoyaltyCustomerSummary

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    @State private var visitCount = 0
    @State private var history: [LoyaltyHistoryEntry]?
    @State private var isStamping = false
    @State private var isDeleting = false
    @State private var showRewardSheet = false
    @State private var confirmDelete = false
    @State private var notice: (title: String, body: String)?
    @State private var errorMessage: String?

    private var displayName: String { customer.firstName.nilIfBlank ?? t("tapMobile.customerDetail.noName") }

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    InitialsAvatar(name: customer.firstName.isEmpty ? customer.email : customer.firstName, size: 64)
                    Text(displayName).font(.title3.bold())
                    Text(customer.email).font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        if customer.marketingOptIn {
                            StatusPill(label: t("tapMobile.customerDetail.marketingConsent"), variant: .info)
                        }
                        if !customer.status.isEmpty {
                            StatusPill(label: customer.status, variant: customer.status == "active" ? .success : .neutral)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(visitCount)").font(.largeTitle.bold()).monospacedDigit()
                        Text(t("tapMobile.customerDetail.ofMax", ["max": customer.maxVisits])).foregroundStyle(.secondary)
                    }
                    ProgressView(value: min(Double(visitCount) / Double(customer.maxVisits), 1))
                        .tint(Theme.loyaltyAccent)
                }
                HStack {
                    detailStat(t("tapMobile.customerDetail.statCurrent"), visitCount)
                    detailStat(t("tapMobile.customerDetail.statTotalEarned"), visitCount)
                    detailStat(t("tapMobile.customerDetail.statRedeemed"), 0)
                }
                if let joined = customer.createdAt, !joined.isEmpty {
                    LabeledContent(t("tapMobile.customerDetail.joined"), value: Formatting.mediumDate(joined))
                }
                if let last = customer.lastStampAt {
                    LabeledContent(t("tapMobile.customerDetail.lastVisit"), value: Formatting.mediumDate(last))
                }
            }

            Section(t("tapMobile.customerDetail.stampHistory")) {
                if let history {
                    if history.isEmpty {
                        Text(t("tapMobile.customerDetail.noHistory")).foregroundStyle(.secondary)
                    }
                    ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                        let isStamp = entry.type.hasPrefix("stamp")
                        HStack {
                            StatusPill(label: isStamp ? t("tapMobile.customerDetail.historyStamp") : t("tapMobile.customerDetail.historyEmail"),
                                       variant: isStamp ? .warning : .info)
                            if let actor = entry.actor { Text(actor).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Text(Formatting.dateTime(entry.date)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    ProgressView()
                }
            }

            Section {
                Button { Task { await stamp() } } label: {
                    Label(isStamping ? t("tapMobile.customerDetail.stamping") : t("tapMobile.customerDetail.addStamp"), systemImage: "star")
                }
                .disabled(isStamping)
                Button { showRewardSheet = true } label: {
                    Label(t("tapMobile.customerDetail.sendReward"), systemImage: "gift")
                }
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label(isDeleting ? t("tapMobile.customerDetail.deleting") : t("tapMobile.customerDetail.deleteCustomer"), systemImage: "trash")
                }
                .disabled(isDeleting)
            }
        }
        .navigationTitle(displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if history == nil { visitCount = customer.visitCount } }
        .task { await loadHistory() }
        .sheet(isPresented: $showRewardSheet) {
            SendRewardSheet(customer: customer) {
                showRewardSheet = false
                Task { await loadHistory() }
            }
        }
        .confirmationDialog(t("tapMobile.customerDetail.deleteTitle"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(t("tapMobile.customerDetail.deleteButton"), role: .destructive) { Task { await delete() } }
        } message: {
            Text(t("tapMobile.customerDetail.deleteConfirm", ["name": customer.firstName.nilIfBlank ?? customer.email]))
        }
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice?.body ?? "") }
        .errorAlert($errorMessage)
    }

    private func detailStat(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.headline).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func loadHistory() async {
        history = (try? await api.loyaltyHistory(customerId: customer.customerId)) ?? history ?? []
    }

    private func stamp() async {
        isStamping = true
        defer { isStamping = false }
        do {
            visitCount = try await api.stampCustomer(customer.customerId)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            notice = (t("tapMobile.customerDetail.stampedTitle"), t("tapMobile.customerDetail.stampedBody", ["count": visitCount]))
            await loadHistory()
        } catch {
            errorMessage = t("tapMobile.customerDetail.stampFailed")
        }
    }

    private func delete() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await api.deleteLoyaltyCustomer(customer.customerId)
            dismiss()
        } catch {
            errorMessage = t("tapMobile.customerDetail.deleteFailed")
        }
    }
}

private struct SendRewardSheet: View {
    let customer: LoyaltyCustomerSummary
    let onSent: () -> Void

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var rewardText = ""
    @State private var validDays = 30
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. Free coffee", text: $rewardText)
                } header: {
                    Text(t("tapMobile.customerDetail.whatGiving"))
                } footer: {
                    Text(t("tapMobile.customerDetail.rewardDesc", ["name": customer.firstName.nilIfBlank ?? customer.email]))
                }
                Section {
                    Picker(t("tapMobile.customerDetail.validFor"), selection: $validDays) {
                        ForEach([7, 14, 30, 90], id: \.self) { Text(t("tapMobile.customerDetail.days", ["count": $0])).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(t("tapMobile.customerDetail.validFor"))
                } footer: {
                    Text(t("tapMobile.customerDetail.emailNote", ["email": customer.email]))
                }
            }
            .navigationTitle(t("tapMobile.customerDetail.sendRewardTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSending ? t("tapMobile.customerDetail.sendingReward") : t("tapMobile.customerDetail.sendReward")) {
                        Task { await send() }
                    }
                    .disabled(isSending || rewardText.nilIfBlank == nil)
                }
            }
            .errorAlert($errorMessage)
        }
        .presentationDetents([.medium, .large])
    }

    private func send() async {
        guard let text = rewardText.nilIfBlank else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await api.sendReward(customerId: customer.customerId, rewardText: text, validDays: validDays)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onSent()
        } catch {
            errorMessage = t("tapMobile.customerDetail.rewardFailed")
        }
    }
}

// MARK: - Customer settings (loyalty/customer-settings.tsx)

struct LoyaltyCustomerSettingsView: View {
    @Environment(APIClient.self) private var api

    @State private var segments = LoyaltySegments()
    @State private var saved = LoyaltySegments()
    @State private var hasLoaded = false
    @State private var loadError: String?
    @State private var isSaving = false
    @State private var showSaved = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Text(t("tapMobile.customerSettings.subtitle")).font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            Section(t("tapMobile.customerSettings.thresholdsTitle")) {
                stepper("tapMobile.customerSettings.regularVisits", $segments.segRegularVisits)
                stepper("tapMobile.customerSettings.regularMonths", $segments.segRegularMonths)
                stepper("tapMobile.customerSettings.lapsedDays", $segments.segLapsedDays)
                stepper("tapMobile.customerSettings.vipTopPct", $segments.segVipTopPct)
                stepper("tapMobile.customerSettings.vipMinVisits", $segments.segVipMinVisits)
            }
            Section {
                Picker(t("tapMobile.customerSettings.venueType"), selection: $segments.venueType) {
                    ForEach(LoyaltySegments.venueTypes, id: \.self) {
                        Text(t("tapMobile.customerSettings.venue.\($0)")).tag($0)
                    }
                }
                Toggle(isOn: $segments.askMailingList) {
                    VStack(alignment: .leading) {
                        Text(t("tapMobile.customerSettings.askMailingList"))
                        Text(t("tapMobile.customerSettings.askMailingListDesc")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section(t("tapMobile.customerSettings.responsibilitiesTitle")) {
                Text(t("tapMobile.customerSettings.responsibilitiesIntro"))
                Text(t("tapMobile.customerSettings.responsibilitiesSender"))
                Text(t("tapMobile.customerSettings.responsibilitiesRequests"))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .navigationTitle(t("tapMobile.customerSettings.headerTitle"))
        .tracksUnsavedEdits(segments != saved)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? t("tapMobile.customerSettings.saving") : t("tapMobile.customerSettings.save")) {
                    Task { await save() }
                }
                .disabled(isSaving || !hasLoaded)
            }
        }
        .loadState(isLoading: !hasLoaded && loadError == nil, hasContent: hasLoaded, error: loadError) { await load() }
        .task { if !hasLoaded { await load() } }
        .alert(t("tapMobile.customerSettings.savedTitle"), isPresented: $showSaved) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(t("tapMobile.customerSettings.savedBody")) }
        .errorAlert($errorMessage)
    }

    private func stepper(_ key: String, _ value: Binding<Int>) -> some View {
        Stepper(value: value, in: 0...999) {
            LabeledContent(t(key), value: "\(value.wrappedValue)")
        }
    }

    private func load() async {
        do {
            segments = try await api.loyaltySegments()
            if segments.venueType.isEmpty { segments.venueType = "other" }
            saved = segments
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            let sent = segments
            try await api.saveLoyaltySegments(sent)
            saved = sent
            showSaved = true
        } catch {
            errorMessage = t("tapMobile.customerSettings.saveFailed")
        }
    }
}

// MARK: - Insights (loyalty/insights.tsx)

struct LoyaltyInsightsView: View {
    @Environment(APIClient.self) private var api
    @Environment(AppRouter.self) private var router

    @State private var period = "28d"
    @State private var data: LoyaltyInsightsResponse?
    @State private var isLoading = false
    @State private var loadError: String?

    private static let periods: [(id: String, label: String, display: String)] = [
        ("7d", "7d", "7D"), ("28d", "30d", "30D"), ("90d", "90d", "90D"),
    ]

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("tapMobile.loyaltyInsights.sectionLabel")).font(.caption.bold()).foregroundStyle(Theme.loyaltyAccent)
                    Text(t("tapMobile.loyaltyInsights.pageTitle")).font(.title3.bold())
                    Text(t("tapMobile.loyaltyInsights.pageSubtitle")).font(.subheadline).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)

                Picker("", selection: $period) {
                    ForEach(Self.periods, id: \.id) { Text($0.label).tag($0.id) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }

            if let stats = data?.stats {
                let periodLabel = t("tapMobile.loyaltyInsights.periodLabel",
                                    ["period": Self.periods.first { $0.id == period }?.display ?? "30D"])
                Section {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        Button { router.loyaltyPath.append(.customers) } label: {
                            MetricCard(title: t("tapMobile.loyaltyInsights.statCurrentlyEnrolled"), value: "\(stats.activePassHolders)",
                                       systemImage: "person.2", color: Theme.loyaltyAccent, caption: t("tapMobile.loyaltyInsights.periodAllTime"))
                        }
                        .buttonStyle(.plain)
                        MetricCard(title: t("tapMobile.loyaltyInsights.statStampsIssued"), value: "\(stats.stampsGiven)",
                                   systemImage: "star", color: Theme.loyaltyAccent, caption: periodLabel)
                        MetricCard(title: t("tapMobile.loyaltyInsights.statRewardsRedeemed"), value: "\(stats.rewardsRedeemed)",
                                   systemImage: "gift", color: Theme.loyaltyAccent, caption: periodLabel)
                        Button { router.loyaltyPath.append(.customers) } label: {
                            MetricCard(title: t("tapMobile.loyaltyInsights.statNewEnrollments"), value: "\(stats.newCustomers)",
                                       systemImage: "person.badge.plus", color: Theme.loyaltyAccent, caption: periodLabel)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                chartSection("tapMobile.loyaltyInsights.chartEnrollmentsLabel", "tapMobile.loyaltyInsights.chartNewEnrollments", data?.timeseries)
                chartSection("tapMobile.loyaltyInsights.chartActivityLabel", "tapMobile.loyaltyInsights.chartStampsIssued", data?.stampsTimeseries)
                chartSection("tapMobile.loyaltyInsights.chartOutcomesLabel", "tapMobile.loyaltyInsights.chartRewardsRedeemed", data?.rewardsTimeseries)

                if stats.newCustomers == 0 && stats.stampsGiven == 0 && stats.rewardsRedeemed == 0 && stats.activePassHolders == 0 {
                    ContentUnavailableView {
                        Label(t("tapMobile.loyaltyInsights.emptyTitle"), systemImage: "chart.bar")
                    } description: { Text(t("tapMobile.loyaltyInsights.emptyBody")) }
                    .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle(t("tapMobile.loyaltyInsights.headerTitle"))
        .loadState(isLoading: isLoading, hasContent: data != nil, error: loadError) { await load() }
        .refreshable { await load() }
        .task(id: period) { await load() }
    }

    @ViewBuilder
    private func chartSection(_ labelKey: String, _ titleKey: String, _ points: [TimeseriesPoint]?) -> some View {
        if let points, !points.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(t(labelKey)).font(.caption.bold()).foregroundStyle(Theme.loyaltyAccent)
                    Text(t(titleKey)).font(.headline)
                    Chart(points) { point in
                        LineMark(
                            x: .value("Date", Formatting.date(from: point.date) ?? .now, unit: .day),
                            y: .value("Count", point.count)
                        )
                        .foregroundStyle(Theme.loyaltyAccent)
                        .interpolationMethod(.monotone)
                    }
                    .chartYScale(domain: 0...max(4, points.map(\.count).max() ?? 0))
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                        AxisGridLine(); AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    } }
                    .frame(height: 160)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            data = try await api.loyaltyInsights(period: period)
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }
}

// MARK: - Shared pass appearance editor (rewards.tsx / stamp-card.tsx)

/// Editable pass state shared by the rewards and stamp-card screens.
struct PassAppearanceDraft: Equatable {
    var bgColor: Color
    var textColor: Color
    var logoUrl: String?
    var coverUrl: String?
    var showNearby = false
    var lockScreenMessage = ""
    var latitude = ""
    var longitude = ""

    init(_ appearance: PassAppearance?, showNearby: Bool?, defaultBg: Color, defaultText: Color) {
        bgColor = Color(hexString: appearance?.bgColor) ?? defaultBg
        textColor = Color(hexString: appearance?.textColor) ?? defaultText
        logoUrl = appearance?.logoUrl?.nilIfBlank
        coverUrl = appearance?.coverUrl?.nilIfBlank
        self.showNearby = showNearby ?? false
        lockScreenMessage = appearance?.lockScreenMessage ?? ""
        latitude = appearance?.latitude ?? ""
        longitude = appearance?.longitude ?? ""
    }

    var appearance: PassAppearance {
        PassAppearance(
            bgColor: bgColor.hexString, textColor: textColor.hexString,
            coverUrl: coverUrl, logoUrl: logoUrl,
            lockScreenMessage: lockScreenMessage.nilIfBlank,
            latitude: latitude.nilIfBlank, longitude: longitude.nilIfBlank
        )
    }
}

/// Wallet pass preview with logo / cover pickers — ports `WalletPassPreview`.
private struct WalletPassPreview: View {
    @Binding var draft: PassAppearanceDraft
    let businessName: String
    var stampsRequired: Int?

    @Environment(APIClient.self) private var api
    @State private var logoItem: PhotosPickerItem?
    @State private var coverItem: PhotosPickerItem?
    @State private var uploading: String?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                PhotosPicker(selection: $logoItem, matching: .images) {
                    Group {
                        if let logo = draft.logoUrl {
                            RemoteImage(url: logo).clipShape(RoundedRectangle(cornerRadius: 6))
                        } else {
                            Image(systemName: "photo.badge.plus").foregroundStyle(draft.textColor.opacity(0.7))
                        }
                    }
                    .frame(width: 36, height: 36)
                    .overlay { if uploading == "logo" { ProgressView() } }
                }
                .accessibilityLabel("Logo")
                .contextMenu { if draft.logoUrl != nil { Button(t("mobile.common.delete"), role: .destructive) { draft.logoUrl = nil } } }
                Text(businessName).font(.headline).foregroundStyle(draft.textColor).lineLimit(1)
                Spacer()
            }
            .padding(14)

            PhotosPicker(selection: $coverItem, matching: .images) {
                ZStack {
                    if let cover = draft.coverUrl {
                        RemoteImage(url: cover)
                    } else {
                        draft.textColor.opacity(0.08)
                            .overlay(Image(systemName: "photo.badge.plus").font(.title2).foregroundStyle(draft.textColor.opacity(0.6)))
                    }
                    if let stampsRequired {
                        stampGrid(stampsRequired)
                    }
                    if uploading == "cover" { ProgressView() }
                }
                .frame(height: 130)
                .clipped()
            }
            .accessibilityLabel("Cover image")
            .contextMenu { if draft.coverUrl != nil { Button(t("mobile.common.delete"), role: .destructive) { draft.coverUrl = nil } } }

            Image(systemName: "qrcode")
                .font(.system(size: 56))
                .foregroundStyle(.black)
                .padding(8)
                .background(.white, in: RoundedRectangle(cornerRadius: 8))
                .frame(maxWidth: .infinity)
                .padding(16)
                .accessibilityHidden(true)
        }
        .background(draft.bgColor, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
        .onChange(of: logoItem) { _, item in Task { await upload(item, type: "logo") } }
        .onChange(of: coverItem) { _, item in Task { await upload(item, type: "cover") } }
        .errorAlert($errorMessage, title: "Upload failed")
    }

    private func stampGrid(_ count: Int) -> some View {
        let columns = Array(repeating: GridItem(.fixed(22), spacing: 6), count: min(max(count, 1), 10))
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<min(count, 20), id: \.self) { _ in
                Circle().strokeBorder(draft.textColor.opacity(0.8), lineWidth: 1.5).frame(width: 22, height: 22)
            }
        }
        .padding(8)
        .background(draft.bgColor.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private func upload(_ item: PhotosPickerItem?, type: String) async {
        guard let item else { return }
        uploading = type
        defer {
            uploading = nil
            if type == "logo" { logoItem = nil } else { coverItem = nil }
        }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  let jpeg = UIImage(data: raw)?.jpegData(compressionQuality: 0.8) else { return }
            let url = try await api.uploadBrandingImage(jpeg, type: type)
            if type == "logo" { draft.logoUrl = url } else { draft.coverUrl = url }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Colour rows + lock-screen settings — shared form sections.
private struct PassAppearanceSections: View {
    @Binding var draft: PassAppearanceDraft
    let keyPrefix: String

    var body: some View {
        Section {
            ColorPicker(selection: $draft.bgColor, supportsOpacity: false) {
                VStack(alignment: .leading) {
                    Text(t("\(keyPrefix).bgColourLabel"))
                    Text(t("\(keyPrefix).bgColourSub")).font(.caption).foregroundStyle(.secondary)
                }
            }
            ColorPicker(selection: $draft.textColor, supportsOpacity: false) {
                VStack(alignment: .leading) {
                    Text(t("\(keyPrefix).textColourLabel"))
                    Text(t("\(keyPrefix).textColourSub")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }

        Section {
            Toggle(t("tapMobile.lockScreen.toggleLabel"), isOn: $draft.showNearby)
            if draft.showNearby {
                TextField(t("tapMobile.lockScreen.defaultMessage"), text: $draft.lockScreenMessage)
                LabeledContent("Latitude") {
                    TextField("51.5074", text: $draft.latitude)
                        .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                }
                LabeledContent("Longitude") {
                    TextField("-0.1278", text: $draft.longitude)
                        .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                }
            }
        } header: {
            Text(t("tapMobile.lockScreen.title"))
        } footer: {
            Text(t("tapMobile.lockScreen.hint"))
        }
    }
}

// MARK: - Rewards / engagement pass (loyalty/rewards.tsx)

struct LoyaltyRewardsView: View {
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    @State private var programme: LoyaltyProgramme?
    @State private var draft = PassAppearanceDraft(nil, showNearby: nil, defaultBg: Color(hex: 0x2C50CA), defaultText: .white)
    @State private var saved: PassAppearanceDraft?
    @State private var hasLoaded = false
    @State private var loadError: String?
    @State private var isPublishing = false
    @State private var showPublished = false
    @State private var errorMessage: String?

    private var businessName: String {
        programme?.name.nilIfBlank ?? t("tapMobile.loyaltyRewards.businessNameFallback")
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("tapMobile.loyaltyRewards.headerSubtitle")).foregroundStyle(.secondary)
                    Text(t("tapMobile.loyaltyRewards.loyaltySection")).font(.subheadline.bold()).padding(.top, 6)
                    Text(t("tapMobile.loyaltyRewards.passBody")).font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
                WalletPassPreview(draft: $draft, businessName: businessName)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            }

            PassAppearanceSections(draft: $draft, keyPrefix: "tapMobile.loyaltyRewards")

            Section {
                included("heart", "welcomeReward")
                included("gift", "birthdayReward")
                included("bubble.left", "winbackReward")
                included("star.bubble", "googleReview")
            } footer: {
                Text(t("tapMobile.loyaltyRewards.stampCardFooter"))
            }
        }
        .navigationTitle(t("tapMobile.loyaltyRewards.headerTitle"))
        .tracksUnsavedEdits(saved != nil && draft != saved)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isPublishing ? t("tapMobile.loyaltyRewards.publishingButton") : t("tapMobile.loyaltyRewards.publishButton")) {
                    Task { await publish() }
                }
                .disabled(isPublishing || !hasLoaded)
                .accessibilityLabel(isPublishing ? t("tapMobile.loyaltyRewards.publishingA11y") : t("tapMobile.loyaltyRewards.publishA11y"))
            }
        }
        .loadState(isLoading: !hasLoaded && loadError == nil, hasContent: hasLoaded, error: loadError) { await load() }
        .task { if !hasLoaded { await load() } }
        .alert(t("tapMobile.loyaltyRewards.publishedTitle"), isPresented: $showPublished) {
            Button(t("mobile.common.done")) { dismiss() }
        } message: { Text(t("tapMobile.loyaltyRewards.publishedBody")) }
        .errorAlert($errorMessage)
    }

    private func included(_ icon: String, _ key: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(t("tapMobile.loyaltyRewards.\(key)Title")).font(.subheadline.weight(.medium))
                Text(t("tapMobile.loyaltyRewards.\(key)Desc")).font(.caption).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon).foregroundStyle(Theme.brandBlue)
        }
    }

    private func load() async {
        do {
            programme = try await api.loyaltyProgramme()
            draft = PassAppearanceDraft(programme?.passAppearance, showNearby: programme?.showNearby,
                                        defaultBg: Color(hex: 0x2C50CA), defaultText: .white)
            saved = draft
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func publish() async {
        isPublishing = true
        defer { isPublishing = false }
        do {
            var body = ProgrammeSaveBody(programme, isActive: true)
            body.showNearby = draft.showNearby
            body.passAppearance = draft.appearance
            let sent = draft
            try await api.saveLoyaltyProgramme(body)
            saved = sent
            showPublished = true
        } catch {
            errorMessage = t("tapMobile.loyaltyRewards.errorPublishBody")
        }
    }
}

// MARK: - Stamp card (loyalty/stamp-card.tsx)

struct LoyaltyStampCardView: View {
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    private static let maxTiers = 5 // including the primary tier
    private static let defaultBg = Color(hex: 0x1A1A2E)
    private static let cooldowns = ["none", "1h", "4h", "12h", "24h"]

    @State private var programme: LoyaltyProgramme?
    @State private var name = ""
    @State private var rewardName = ""
    @State private var visitsRequired = 10
    @State private var cooldown = "none"
    @State private var draft = PassAppearanceDraft(nil, showNearby: nil, defaultBg: defaultBg, defaultText: .white)
    @State private var extraTiers: [LoyaltyRewardTier] = []
    @State private var baseline: Snapshot?
    @State private var hasLoaded = false
    @State private var loadError: String?
    @State private var isSaving = false
    @State private var confirmUnpublish = false
    @State private var notice: (title: String, body: String, dismissAfter: Bool)?
    @State private var errorMessage: String?

    private var termsLocked: Bool { programme?.termsLocked ?? false }

    /// Form state compared against the last loaded/saved values to detect edits.
    private struct Snapshot: Equatable {
        var name: String, rewardName: String, visitsRequired: Int, cooldown: String
        var draft: PassAppearanceDraft, extraTiers: [LoyaltyRewardTier]
    }

    private var snapshot: Snapshot {
        Snapshot(name: name, rewardName: rewardName, visitsRequired: visitsRequired,
                 cooldown: cooldown, draft: draft, extraTiers: extraTiers)
    }

    private var isDirty: Bool { baseline != nil && snapshot != baseline }

    var body: some View {
        Form {
            if termsLocked {
                Section {
                    Label(t("tapMobile.stampCard.lockedBanner"), systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(.orange)
                }
            }

            Section {
                WalletPassPreview(draft: $draft, businessName: name, stampsRequired: visitsRequired)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            } header: {
                Text(t("tapMobile.stampCard.appearanceSection"))
            } footer: {
                Text(t("tapMobile.stampCard.colourHint"))
            }

            PassAppearanceSections(draft: $draft, keyPrefix: "tapMobile.stampCard")

            Section {
                LabeledContent(t("tapMobile.stampCard.programmeNameLabel")) {
                    TextField(t("tapMobile.stampCard.programmeNamePlaceholder"), text: $name).multilineTextAlignment(.trailing)
                }
                LabeledContent(t("tapMobile.stampCard.rewardNameLabel")) {
                    TextField(t("tapMobile.stampCard.rewardNamePlaceholder"), text: $rewardName).multilineTextAlignment(.trailing)
                }
                .disabled(termsLocked)
                Stepper(value: $visitsRequired, in: 1...50) {
                    LabeledContent(t("tapMobile.stampCard.stampsRequiredLabel"), value: "\(visitsRequired)")
                }
                .disabled(termsLocked)
            }

            ForEach($extraTiers) { $tier in
                Section(t("tapMobile.stampCard.tierTitle", ["number": tier.sortOrder + 1])) {
                    LabeledContent(t("tapMobile.stampCard.tierRewardLabel")) {
                        TextField(t("tapMobile.stampCard.tierRewardPlaceholder"), text: $tier.rewardName).multilineTextAlignment(.trailing)
                    }
                    Stepper(value: $tier.visitsRequired, in: 1...200) {
                        LabeledContent(t("tapMobile.stampCard.tierStampsLabel"), value: "\(tier.visitsRequired)")
                    }
                    Button(t("tapMobile.stampCard.tierRemoveButton"), role: .destructive) {
                        Task { await removeTier(tier) }
                    }
                    .accessibilityLabel(t("tapMobile.stampCard.tierRemoveA11y"))
                }
            }

            if extraTiers.count + 1 < Self.maxTiers {
                Section {
                    Button {
                        let next = (extraTiers.map(\.sortOrder).max() ?? 0) + 1
                        extraTiers.append(LoyaltyRewardTier(id: nil, rewardName: "", visitsRequired: visitsRequired * 2, sortOrder: next))
                    } label: {
                        Label(extraTiers.isEmpty ? t("tapMobile.stampCard.addSecondTier") : t("tapMobile.stampCard.addAnotherTier"),
                              systemImage: "plus")
                    }
                }
            }

            Section {
                Picker(t("tapMobile.stampCard.cooldownLabel"), selection: $cooldown) {
                    ForEach(Self.cooldowns, id: \.self) { Text(t("tapMobile.stampCard.cooldown\($0 == "none" ? "None" : $0)")).tag($0) }
                }
            } footer: {
                Text(t("tapMobile.stampCard.cooldownHint"))
            }

            if programme?.isActive == true {
                Section {
                    Button(t("tapMobile.stampCard.unpublishButton"), role: .destructive) { confirmUnpublish = true }
                } footer: {
                    Text(t("tapMobile.stampCard.unpublishFooter"))
                }
            }
        }
        .navigationTitle(t("tapMobile.stampCard.headerTitle"))
        .tracksUnsavedEdits(isDirty)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? t("tapMobile.stampCard.savingButton") : t("tapMobile.stampCard.saveButton")) {
                    Task { await save() }
                }
                .disabled(!isDirty || isSaving)
                .accessibilityLabel(isSaving ? t("tapMobile.stampCard.savingA11y") : t("tapMobile.stampCard.saveA11y"))
            }
        }
        .loadState(isLoading: !hasLoaded && loadError == nil, hasContent: hasLoaded, error: loadError) { await load() }
        .task { if !hasLoaded { await load() } }
        .confirmationDialog(t("tapMobile.stampCard.unpublishAlertTitle"), isPresented: $confirmUnpublish, titleVisibility: .visible) {
            Button(t("tapMobile.stampCard.unpublishConfirm"), role: .destructive) { Task { await unpublish() } }
        } message: { Text(t("tapMobile.stampCard.unpublishAlertBody")) }
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done")) { if notice?.dismissAfter == true { dismiss() } }
        } message: { Text(notice?.body ?? "") }
        .errorAlert($errorMessage)
    }

    private func load() async {
        do {
            let loaded = try await api.loyaltyProgramme()
            programme = loaded
            name = loaded?.name.nilIfBlank ?? t("tapMobile.stampCard.defaultProgrammeName")
            rewardName = loaded?.reward?.rewardName ?? ""
            visitsRequired = loaded?.reward?.visitsRequired ?? 10
            cooldown = loaded?.cooldown ?? "none"
            draft = PassAppearanceDraft(loaded?.passAppearance, showNearby: loaded?.showNearby, defaultBg: Self.defaultBg, defaultText: .white)
            extraTiers = (loaded?.rewardTiers ?? []).filter { $0.sortOrder > 0 }.sorted { $0.sortOrder < $1.sortOrder }
            baseline = snapshot
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func removeTier(_ tier: LoyaltyRewardTier) async {
        if tier.id != nil, let programId = programme?.id {
            try? await api.deleteRewardTier(programId: programId, sortOrder: tier.sortOrder) // best effort, like RN
        }
        extraTiers.removeAll { $0.sortOrder == tier.sortOrder }
    }

    private func save() async {
        guard let trimmedName = name.nilIfBlank else { errorMessage = t("tapMobile.stampCard.errorProgrammeName"); return }
        guard let trimmedReward = rewardName.nilIfBlank else { errorMessage = t("tapMobile.stampCard.errorRewardName"); return }
        if extraTiers.contains(where: { $0.rewardName.nilIfBlank == nil }) { errorMessage = t("tapMobile.stampCard.errorTierName"); return }
        if extraTiers.contains(where: { $0.visitsRequired < 1 }) { errorMessage = t("tapMobile.stampCard.errorTierStamps"); return }

        isSaving = true
        defer { isSaving = false }
        do {
            var body = ProgrammeSaveBody(programme, isActive: true)
            body.name = trimmedName
            body.rename(reward: trimmedReward)
            body.visitsRequired = visitsRequired
            body.cooldown = cooldown
            body.showNearby = draft.showNearby
            body.passAppearance = draft.appearance
            let savedId = try await api.saveLoyaltyProgramme(body)
            if let programId = savedId ?? programme?.id {
                for tier in extraTiers {
                    let saved = programme?.rewardTiers?.first { $0.id != nil && $0.id == tier.id }
                    try await api.addRewardTier(programId: programId, tier: tier, saved: saved)
                }
            }
            notice = (t("tapMobile.stampCard.savedTitle"), t("tapMobile.stampCard.savedBody"), false)
            await load()
        } catch {
            errorMessage = t("tapMobile.stampCard.errorSaveBody")
        }
    }

    private func unpublish() async {
        guard let programme else { return }
        do {
            try await api.saveLoyaltyProgramme(ProgrammeSaveBody(programme, isActive: false))
            notice = (t("tapMobile.stampCard.unpublishedTitle"), t("tapMobile.stampCard.unpublishedBody"), true)
        } catch {
            errorMessage = t("tapMobile.stampCard.errorUnpublishBody")
        }
    }
}

// MARK: - Campaigns (loyalty/campaigns.tsx)

struct LoyaltyCampaignsView: View {
    @Environment(APIClient.self) private var api

    private enum CampaignTab: Hashable { case new, campaigns }
    private static let segments = [("all", "segAll"), ("active", "segActive"), ("lapsed", "segLapsed"), ("new", "segNew")]
    private static let timings = [("now", "timingNow"), ("later", "timingLater"), ("biweekly", "timingBiweekly"), ("monthly", "timingMonthly")]

    @State private var tab: CampaignTab = .new
    @State private var segment = "all"
    @State private var reward = ""
    @State private var subjectLine = ""
    @State private var timing = "now"
    @State private var validDays = 30
    @State private var remindBeforeExpiry = true
    @State private var counts: CampaignCountsResponse?
    @State private var campaigns: [LoyaltyCampaign]?
    @State private var isSending = false
    @State private var notice: (title: String, body: String)?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Text(t("tapMobile.campaigns.subtitle")).font(.subheadline).foregroundStyle(.secondary)
                Picker("", selection: $tab) {
                    Text(t("tapMobile.campaigns.tabNew")).tag(CampaignTab.new)
                    Text(t("tapMobile.campaigns.tabCampaigns")).tag(CampaignTab.campaigns)
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)

            if tab == .new { newCampaignSections } else { campaignListSections }
        }
        .navigationTitle(t("tapMobile.campaigns.headerTitle"))
        .task(id: segment) { counts = try? await api.campaignCounts(segment: segment) }
        .task { await loadCampaigns() }
        .refreshable {
            counts = try? await api.campaignCounts(segment: segment)
            await loadCampaigns()
        }
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice?.body ?? "") }
        .errorAlert($errorMessage)
    }

    @ViewBuilder
    private var newCampaignSections: some View {
        Section(t("tapMobile.campaigns.step1Title")) {
            Picker("", selection: $segment) {
                ForEach(Self.segments, id: \.0) { Text(t("tapMobile.campaigns.\($0.1)")).tag($0.0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Text("\(counts?.counts.eligible ?? 0)").font(.title2.bold()).monospacedDigit()
                Text(t("tapMobile.campaigns.willGetThis")).foregroundStyle(.secondary)
            }
            countRow("tapMobile.campaigns.inGroup", counts?.counts.inGroup)
            countRow("tapMobile.campaigns.noMarketing", counts?.counts.noMarketing)
            countRow("tapMobile.campaigns.emailedRecently", counts?.counts.emailedRecently)
            countRow("tapMobile.campaigns.hasUnusedReward", counts?.counts.hasUnusedReward)
        }

        Section {
            TextField("e.g. Free coffee", text: $reward)
                .onChange(of: reward) { _, v in if v.count > 200 { reward = String(v.prefix(200)) } }
            FlowLayout(spacing: 8) {
                ForEach(rewardSuggestions, id: \.self) { chip in
                    Button(chip) { reward = chip }.buttonStyle(.bordered).buttonBorderShape(.capsule).font(.caption)
                }
            }
        } header: {
            Text(t("tapMobile.campaigns.step2Title"))
        } footer: {
            Text(t("tapMobile.campaigns.rewardAutoTranslate"))
        }

        Section {
            TextField(t("tapMobile.campaigns.subjectPlaceholder"), text: $subjectLine)
                .onChange(of: subjectLine) { _, v in if v.count > 200 { subjectLine = String(v.prefix(200)) } }
        } header: {
            Text(t("tapMobile.campaigns.step3Title"))
        } footer: {
            Text(t("tapMobile.campaigns.subjectHint"))
        }

        Section(t("tapMobile.campaigns.step4Title")) {
            Picker("", selection: $timing) {
                ForEach(Self.timings, id: \.0) { Text(t("tapMobile.campaigns.\($0.1)")).tag($0.0) }
            }
            .pickerStyle(.segmented)
            Stepper(value: $validDays, in: 1...365) {
                LabeledContent(t("tapMobile.campaigns.validDays"), value: "\(validDays)")
            }
            Toggle(t("tapMobile.campaigns.remindExpiry"), isOn: $remindBeforeExpiry)
        }

        Section(t("tapMobile.campaigns.limitsTitle")) {
            LabeledContent(t("tapMobile.campaigns.campaignsSentMonth"), value: "\(counts?.usage?.campaignsThisMonth ?? 0) / 4")
            LabeledContent(t("tapMobile.campaigns.emailsSentMonth"),
                           value: "\((counts?.usage?.emailsThisMonth ?? 0).formatted()) / \(2000.formatted())")
        }

        Section {
            if counts?.counts.eligible == 0 {
                Label(t("tapMobile.campaigns.noEligible"), systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.orange)
            }
            Button {
                Task { await send() }
            } label: {
                if isSending { ProgressView().tint(.white) }
                else { Text(timing == "now" ? t("tapMobile.campaigns.sendNow") : t("tapMobile.campaigns.schedule")) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isSending || reward.nilIfBlank == nil)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    @ViewBuilder
    private var campaignListSections: some View {
        let thirtyDaysAgo = Date.now.addingTimeInterval(-30 * 86_400)
        let recent = (campaigns ?? []).filter { (Formatting.date(from: $0.sentAt) ?? .distantPast) >= thirtyDaysAgo }
        let scheduled = (campaigns ?? []).filter { $0.status == "scheduled" || $0.status == "recurring" }

        Section(t("tapMobile.campaigns.last30Days")) {
            LabeledContent(t("tapMobile.campaigns.statSent"), value: "\(recent.count)")
            LabeledContent(t("tapMobile.campaigns.statReached"), value: "\(recent.reduce(0) { $0 + ($1.sendCount ?? 0) })")
        }
        Section(t("tapMobile.campaigns.scheduled")) {
            if scheduled.isEmpty {
                Text(t("tapMobile.campaigns.nothingScheduled")).foregroundStyle(.secondary)
            }
            ForEach(scheduled) { CampaignRow(campaign: $0) }
        }
        Section(t("tapMobile.campaigns.history")) {
            if let campaigns {
                if campaigns.isEmpty { Text(t("tapMobile.campaigns.noHistory")).foregroundStyle(.secondary) }
                ForEach(campaigns) { CampaignRow(campaign: $0) }
            } else {
                ProgressView()
            }
        }
    }

    private func countRow(_ key: String, _ value: Int?) -> some View {
        LabeledContent(t(key), value: "\(value ?? 0)").font(.subheadline)
    }

    private func loadCampaigns() async {
        if let loaded = try? await api.campaigns() { campaigns = loaded } else if campaigns == nil { campaigns = [] }
    }

    private func send() async {
        guard let rewardText = reward.nilIfBlank else {
            errorMessage = t("tapMobile.campaigns.enterReward")
            return
        }
        isSending = true
        defer { isSending = false }
        do {
            try await api.createCampaign(CreateCampaignBody(
                segment: segment, rewardText: rewardText, subjectLine: subjectLine.nilIfBlank,
                timing: timing, validDays: validDays, remindBeforeExpiry: remindBeforeExpiry
            ))
            notice = (t("tapMobile.campaigns.sentTitle"),
                      timing == "now" ? t("tapMobile.campaigns.sentNowBody") : t("tapMobile.campaigns.scheduledBody"))
            reward = ""; subjectLine = ""; timing = "now"; validDays = 30
            counts = try? await api.campaignCounts(segment: segment)
            await loadCampaigns()
        } catch {
            errorMessage = t("tapMobile.campaigns.sendFailed")
        }
    }
}

private struct CampaignRow: View {
    let campaign: LoyaltyCampaign

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(campaign.rewardText ?? "").font(.subheadline.weight(.medium))
                Text("\(campaign.sentAt.map { Formatting.date(from: $0).map(Formatting.dayMonth) ?? "" } ?? t("tapMobile.campaigns.notSent")) · \(campaign.sendCount ?? 0) \(t("tapMobile.campaigns.sent"))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            StatusPill(label: campaign.status.uppercased(),
                       variant: campaign.status == "sent" ? .success : (campaign.status == "recurring" ? .info : .neutral))
        }
    }
}

// MARK: - Automations (loyalty/automations.tsx)

struct LoyaltyAutomationsView: View {
    @Environment(APIClient.self) private var api

    @State private var automations: [LoyaltyAutomation]?
    @State private var loadError: String?
    @State private var errorMessage: String?

    private func isEnabled(_ type: AutomationType) -> Bool {
        automations?.first { $0.automationType == type.rawValue }?.isEnabled ?? false
    }

    var body: some View {
        List {
            Section {
                Text(t("tapMobile.automations.subtitle")).font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            Section {
                NavigationLink(value: LoyaltyRoute.campaigns) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(t("tapMobile.automations.campaignsTitle")).font(.subheadline.weight(.medium))
                            Text("BETA").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 4))
                        }
                        Text(t("tapMobile.automations.campaignsDesc")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                ForEach(AutomationType.allCases, id: \.self) { type in
                    HStack(spacing: 12) {
                        NavigationLink(value: LoyaltyRoute.automationDetail(type: type)) {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t(type.titleKey)).font(.subheadline.weight(.medium))
                                    Text(t(type.subtitleKey)).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: type.systemImage).foregroundStyle(Theme.brandBlue)
                            }
                        }
                        Toggle("", isOn: Binding(get: { isEnabled(type) }, set: { value in Task { await toggle(type, value) } }))
                            .labelsHidden()
                            .accessibilityLabel(t(type.titleKey))
                    }
                }
            }
        }
        .navigationTitle(t("tapMobile.automations.headerTitle"))
        .loadState(isLoading: automations == nil && loadError == nil, hasContent: automations != nil, error: loadError) { await load() }
        .refreshable { await load() }
        .task { await load() }
        .errorAlert($errorMessage)
    }

    private func load() async {
        do {
            automations = try await api.automations()
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Optimistic toggle with rollback, like RN `useToggleAutomation`.
    private func toggle(_ type: AutomationType, _ value: Bool) async {
        let previous = automations
        if let index = automations?.firstIndex(where: { $0.automationType == type.rawValue }) {
            automations?[index].isEnabled = value
        }
        do {
            try await api.toggleAutomation(type, isEnabled: value)
        } catch {
            automations = previous
            errorMessage = t("tapMobile.automationDetail.errorSaveBody")
        }
        await load()
    }
}

// MARK: - Automation detail (loyalty/automations/[type].tsx)

struct LoyaltyAutomationDetailView: View {
    let automationType: AutomationType

    @Environment(APIClient.self) private var api
    private static let rewardMax = 80

    private struct Settings: Equatable {
        var enabled: Bool, rewardText: String, timing: Int, validDays: Int, subject: String
    }

    private var settings: Settings {
        Settings(enabled: enabled, rewardText: rewardText, timing: timing, validDays: validDays, subject: subject)
    }

    @State private var enabled = false
    @State private var rewardText = ""
    @State private var timing = 0
    @State private var validDays = 0
    @State private var subject = ""
    @State private var saved: Settings?
    @State private var hasLoaded = false
    @State private var loadError: String?
    @State private var isSaving = false
    @State private var isSendingTest = false
    @State private var notice: (title: String, body: String)?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) {
                    VStack(alignment: .leading) {
                        Text(t(automationType.titleKey))
                        if !enabled {
                            Text(t("tapMobile.automationDetail.toggleHint")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(t(automationType.subtitleKey)).textCase(nil)
            }

            Section(t("tapMobile.automationDetail.rewardSection")) {
                if automationType.hasReward {
                    TextField("e.g. Free coffee", text: $rewardText)
                        .onChange(of: rewardText) { _, v in if v.count > Self.rewardMax { rewardText = String(v.prefix(Self.rewardMax)) } }
                    HStack {
                        Spacer()
                        Text("\(rewardText.count)/\(Self.rewardMax)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(rewardSuggestions, id: \.self) { chip in
                            Button(chip) { rewardText = chip }.buttonStyle(.bordered).buttonBorderShape(.capsule).font(.caption)
                        }
                    }
                } else {
                    Text(t("tapMobile.automationDetail.noRewardText")).font(.subheadline).foregroundStyle(.secondary)
                }
            }

            if let timingKey = automationType.timingLabelKey {
                Section(t("tapMobile.automationDetail.timingSection")) {
                    Stepper(value: $timing, in: 0...999) {
                        LabeledContent(t(timingKey), value: "\(timing)")
                    }
                    if automationType.hasValidDays {
                        Stepper(value: $validDays, in: 1...365) {
                            LabeledContent(t("tapMobile.automationDetail.rewardValidDays"), value: "\(validDays)")
                        }
                    }
                }
            }

            Section(t("tapMobile.automationDetail.howItWorksSection")) {
                ForEach(Array(t(automationType.howItWorksKey).components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph).font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section {
                TextField(automationType.defaultSubject, text: $subject)
            } header: {
                Text(t("tapMobile.automationDetail.subjectLabel"))
            } footer: {
                Text(t("tapMobile.automationDetail.subjectHint"))
            }

            Section {
                Button(isSendingTest ? t("tapMobile.automationDetail.sendingTest") : t("tapMobile.automationDetail.sendTest")) {
                    Task { await sendTest() }
                }
                .disabled(isSendingTest)
            } footer: {
                Text(t("tapMobile.automationDetail.sendTestHint"))
            }
        }
        .navigationTitle(t(automationType.titleKey))
        .tracksUnsavedEdits(saved != nil && settings != saved)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? t("tapMobile.automationDetail.savingButton") : t("tapMobile.automationDetail.saveButton")) {
                    Task { await save() }
                }
                .disabled(isSaving || !hasLoaded)
                .accessibilityLabel(isSaving ? t("tapMobile.automationDetail.savingA11y") : t("tapMobile.automationDetail.saveA11y"))
            }
        }
        .loadState(isLoading: !hasLoaded && loadError == nil, hasContent: hasLoaded, error: loadError) { await load() }
        .task { if !hasLoaded { await load() } }
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice?.body ?? "") }
        .errorAlert($errorMessage)
    }

    private func load() async {
        do {
            let loaded = try await api.automations().first { $0.automationType == automationType.rawValue }
            enabled = loaded?.isEnabled ?? false
            rewardText = String((loaded?.rewardText ?? "").prefix(Self.rewardMax))
            timing = loaded?.timingHours ?? automationType.timingDefault
            validDays = loaded?.validDays ?? automationType.validDaysDefault
            subject = loaded?.subjectLine ?? automationType.defaultSubject
            saved = settings
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            // Never show defaults here: saving them would replace the real settings.
            loadError = error.localizedDescription
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let sent = settings
        do {
            try await api.saveAutomation(SaveAutomationBody(
                automationType: automationType.rawValue, isEnabled: enabled,
                timingHours: timing, validDays: validDays,
                subjectLine: subject.nilIfBlank, rewardText: rewardText.nilIfBlank
            ))
            saved = sent
            notice = (t("tapMobile.automationDetail.savedTitle"), t("tapMobile.automationDetail.savedBody"))
        } catch {
            errorMessage = t("tapMobile.automationDetail.errorSaveBody")
        }
    }

    private func sendTest() async {
        isSendingTest = true
        defer { isSendingTest = false }
        do {
            try await api.sendAutomationPreview(automationType)
            notice = (t("tapMobile.automationDetail.testSentTitle"), t("tapMobile.automationDetail.testSentBody"))
        } catch {
            errorMessage = t("tapMobile.automationDetail.testSentFailed")
        }
    }
}
