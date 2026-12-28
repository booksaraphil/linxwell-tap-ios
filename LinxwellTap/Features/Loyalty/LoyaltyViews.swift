import SwiftUI
import Charts

// MARK: - Dashboard (loyalty/index.tsx)

/// One pass, one layout: scanning, the numbers, the pass itself, stamps (a section that is on or off), the lists.
struct LoyaltyDashboardView: View {
    @Environment(APIClient.self) private var api
    @Environment(LocationStore.self) private var locations
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    @State private var programme: LoyaltyProgramme?
    @State private var stats: LoyaltyInsightsStats?
    /// Nil when it couldn't be loaded: then it isn't shown.
    @State private var activity: [LoyaltyActivity]?
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var isPublishing = false
    @State private var showHowItWorks = false
    @State private var showPublished = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let programme {
                dashboard(programme)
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
            // Returning to the dashboard (e.g. after saving the card) → refresh.
            if new.isEmpty && !old.isEmpty { Task { await load() } }
        }
        .alert(t("tapMobile.loyalty.publishedAlertTitle"), isPresented: $showPublished) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(t("tapMobile.loyalty.publishedAlertBody")) }
        .errorAlert($errorMessage)
    }

    // Not set up
    private var setupView: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("tapMobile.loyalty.setupTitle")).font(.title3.bold())
                    Text(cardText("chooseBody", "Both keep your customers coming back. You can add a stamp card later, and turn stamps off and on when you like."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            choice(cardText("passTitle", "Rewards pass"), "gift",
                   cardText("passDetail", "Customers keep your pass in Apple Wallet or Google Wallet. Send them rewards by email, with no stamps."),
                   cardText("passButton", "Set up a rewards pass"), .rewardsPass)
            choice(t("tapMobile.loyalty.stampCardTitle"), "creditcard",
                   cardText("setupDetail2", "The same pass, plus stamps: customers collect one each visit and earn the rewards you choose."),
                   t("tapMobile.loyalty.stampCardButton"), .stampCard)
        }
    }

    private func choice(_ title: String, _ icon: String, _ detail: String, _ button: String, _ route: LoyaltyRoute) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                IconTile(systemImage: icon, size: 36)
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                Button(button) { router.loyaltyPath.append(route) }
                    .buttonStyle(.borderedProminent).padding(.top, 4)
            }
            .padding(.vertical, 6)
        }
    }

    private func dashboard(_ programme: LoyaltyProgramme) -> some View {
        List {
            // With a stamp card, turning stamps on opens it again.
            if !programme.isActive, programme.rewards.isEmpty { paused }

            Section {
                Button { router.isScannerPresented = true } label: {
                    Label(scanTitle(programme), systemImage: "qrcode.viewfinder")
                }
                .buttonStyle(PrimaryButtonStyle())
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    statLink(t("tapMobile.loyalty.statsEnrolled"), stats?.activePassHolders, "person.2", .customers)
                    if programme.stampsOn { statLink(t("tapMobile.loyalty.statsStampsThisWeek"), stats?.stampsGiven, "star", .insights) }
                    statLink(t("tapMobile.loyalty.statsRewardsThisWeek"), stats?.rewardsRedeemed, "gift", .insights)
                    statLink(t("tapMobile.loyalty.statsNewThisWeek"), stats?.newCustomers, "person.badge.plus", .customers)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                LoyaltyWalletCard(form: LoyaltyCardForm(programme, businessName: businessName, stampCard: false), businessName: businessName,
                                  showsStamps: programme.stampsOn, edit: nil)
                    .padding(.vertical, 8)
                NavigationLink(value: programme.rewards.isEmpty ? LoyaltyRoute.rewardsPass : .stampCard) {
                    Label(cardText("changeDesign", "Change the design"), systemImage: "paintbrush")
                }
            } header: { Text(cardText("yourPass", "Your pass")) }

            LoyaltyStampsSection(programme: programme) { now in
                self.programme?.stampsEnabled = now.stampsEnabled
                self.programme?.secondsLeft = now.secondsLeft
                // Turning stamps on opens a card an older version of the app turned off.
                if now.stampsEnabled { self.programme?.isActive = true }
            } onUnsure: { await load() }

            Section {
                NavigationLink(value: LoyaltyRoute.campaigns) { Label(cardText("sendRewards", "Send a reward to a group"), systemImage: "paperplane") }
                NavigationLink(value: LoyaltyRoute.insights) { Label(t("tapMobile.loyalty.navViewAnalytics"), systemImage: "chart.bar") }
                NavigationLink(value: LoyaltyRoute.customers) { Label(t("tapMobile.loyalty.navViewCustomers"), systemImage: "person.2") }
                NavigationLink(value: LoyaltyRoute.automations) { Label(t("tapMobile.loyalty.navAutomations"), systemImage: "sparkles") }
                Button { router.openProfile(.devices) } label: {
                    Label(t("tapMobile.loyalty.navScannerDevices"), systemImage: "wave.3.right")
                }
                .foregroundStyle(.primary)
            }

            if let activity, !activity.isEmpty {
                Section(cardText("recentActivity", "Recent activity")) {
                    ForEach(activity) { entry in
                        NavigationLink(value: LoyaltyRoute.customerDetail(LoyaltyCustomerSummary(customerId: entry.customerId, name: entry.name))) {
                            LoyaltyEventRow(name: entry.name?.nilIfBlank ?? t("tapMobile.customerDetail.noName"), type: entry.type,
                                            rewardName: entry.rewardName, byName: entry.byName, date: Formatting.relative(entry.date))
                        }
                    }
                }
            }
        }
    }

    private var paused: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(t("tapMobile.loyalty.unpublishedTitle")).font(.headline)
                Text(t("tapMobile.loyalty.unpublishedBody")).font(.subheadline).foregroundStyle(.secondary)
            }
            Button { Task { await publish() } } label: {
                if isPublishing { ProgressView() } else { Label(t("tapMobile.loyalty.publishButton"), systemImage: "paperplane") }
            }
            .disabled(isPublishing)
        }
    }

    /// Scanning is also how a reward is used, so it stays while stamps are off.
    private func scanTitle(_ programme: LoyaltyProgramme) -> String {
        programme.stampsOn ? t("tapMobile.loyalty.stampButton") : cardText("scanCard", "Scan a pass")
    }

    private var businessName: String { locations.current?.businessName?.nilIfBlank ?? locations.current?.name ?? "" }

    private func statLink(_ title: String, _ value: Int?, _ icon: String, _ route: LoyaltyRoute) -> some View {
        Button { router.loyaltyPath.append(route) } label: {
            MetricCard(title: title, value: value.map(String.init) ?? "–", systemImage: icon, color: Theme.loyaltyAccent)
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
            // The tiles say "this week".
            async let insightsTask = try? api.loyaltyInsights(period: "7d")
            async let activityTask = try? api.loyaltyActivity(limit: 10)
            programme = try await programmeTask
            stats = await insightsTask?.stats
            activity = await activityTask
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
            try await api.openLoyaltyPass()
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
    @State private var stampsOn = true
    @State private var total = 0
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
                if let summary = LoyaltyCustomerSummary(customer) {
                    NavigationLink(value: LoyaltyRoute.customerDetail(summary)) { CustomerRow(customer: customer, stampsOn: stampsOn) }
                } else {
                    CustomerRow(customer: customer, stampsOn: stampsOn)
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
            stampsOn = response.stampsEnabled ?? true
            total = response.total ?? response.customers.count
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
    let stampsOn: Bool

    /// Where they are on the card; nothing while stamps are off.
    private var stamps: String? {
        guard stampsOn else { return nil }
        guard let length = customer.tripLength, length > 0 else { return t("tapMobile.loyaltyCustomers.visitCount", ["count": customer.visitCount ?? 0]) }
        return onCardText(customer.tripStamps ?? 0, of: length)
    }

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
                if let stamps { Text(stamps).font(.caption2).foregroundStyle(.secondary).monospacedDigit() }
            }
            Spacer()
            if (customer.rewardsAvailable ?? 0) > 0 {
                StatusPill(label: cardText("rewardReady", "Reward ready"), variant: .success)
            } else if let status = customer.status {
                StatusPill(label: status, variant: statusVariant)
            }
        }
        .accessibilityElement(children: .combine)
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

    @State private var period = "30d"
    @State private var data: LoyaltyInsightsResponse?
    @State private var isLoading = false
    @State private var loadError: String?

    private static let periods: [(id: String, label: String, display: String)] = [
        ("7d", "7d", "7D"), ("30d", "30d", "30D"), ("90d", "90d", "90D"),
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

                if let top = data?.topMembers, !top.isEmpty {
                    Section(cardText("topCustomers", "Top customers")) {
                        ForEach(top) { customer in
                            NavigationLink(value: LoyaltyRoute.customerDetail(LoyaltyCustomerSummary(customerId: customer.customerId, name: customer.name))) {
                                HStack(spacing: 12) {
                                    let name = customer.name?.nilIfBlank ?? t("tapMobile.customerDetail.noName")
                                    InitialsAvatar(name: name, color: Theme.loyaltyAccent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(name).font(.subheadline.weight(.medium))
                                        Text(customer.rewards == 0 ? stampsText(customer.stamps)
                                             : cardText("stampsAndRewards", "{{stamps}}, rewards used: {{rewards}}", ["stamps": stampsText(customer.stamps), "rewards": customer.rewards]))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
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
            TextField(rewardPlaceholder, text: $reward)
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
