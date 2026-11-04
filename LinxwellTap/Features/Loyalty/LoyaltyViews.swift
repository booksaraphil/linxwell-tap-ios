import SwiftUI

// MARK: - Types

struct LoyaltyProgramme: Decodable {
    let id: String
    let name: String
    let description: String?
    let isActive: Bool
    let autoEarnEnabled: Bool
    let reward: LoyaltyReward?
}

struct LoyaltyReward: Decodable {
    let id: String
    let rewardType: String
    let rewardValue: Int
    let visitsRequired: Int
    let rewardName: String
}

struct LoyaltyCustomer: Decodable, Identifiable {
    let id: String
    let publicId: String
    let status: String
    let visitCount: Int
    let createdAt: String
    let lastStampAt: String?
    let customers: CustomerInfo?

    var displayName: String {
        if let c = customers {
            return [c.firstName, c.lastName].compactMap { $0 }.joined(separator: " ")
        }
        return "Unknown"
    }

    enum CodingKeys: String, CodingKey {
        case id, status, customers
        case publicId = "public_id"
        case visitCount = "visit_count"
        case createdAt = "created_at"
        case lastStampAt = "last_stamp_at"
    }
}

struct CustomerInfo: Decodable {
    let firstName: String?
    let lastName: String?
    let email: String?
    let phone: String?

    enum CodingKeys: String, CodingKey {
        case email, phone
        case firstName = "first_name"
        case lastName = "last_name"
    }
}

struct LoyaltyInsightsStats: Decodable {
    let newCustomers: Int
    let stampsGiven: Int
    let rewardsRedeemed: Int
    let activePassHolders: Int
}

struct CustomersResponse: Decodable {
    let customers: [LoyaltyCustomer]
    let total: Int
    let maxVisits: Int
}

struct HistoryEntry: Decodable, Identifiable {
    var id: String { "\(type)-\(date)" }
    let type: String
    let actor: String?
    let date: String
}

struct AutomationItem: Decodable, Identifiable {
    let type: String
    let enabled: Bool
    let subject: String?
    let body: String?

    var id: String { type }
}

// MARK: - Dashboard

/// Loyalty dashboard — matches loyalty/index.tsx
struct LoyaltyDashboardView: View {
    @Environment(APIClient.self) private var api
    @State private var programme: LoyaltyProgramme?
    @State private var isLoading = true

    var body: some View {
        List {
            if let programme {
                Section {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(programme.name)
                                .font(.appHeadline)
                            if let desc = programme.description {
                                Text(desc)
                                    .font(.appCaption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        Spacer()
                        Text(programme.isActive ? "Active" : "Inactive")
                            .font(.appSmall)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(programme.isActive ? .green.opacity(0.15) : .red.opacity(0.15))
                            .foregroundStyle(programme.isActive ? .green : .red)
                            .clipShape(Capsule())
                    }
                }

                if let reward = programme.reward {
                    Section("Current Reward") {
                        HStack {
                            Image(systemName: "gift")
                                .foregroundStyle(Theme.brandBlue)
                            VStack(alignment: .leading) {
                                Text(reward.rewardName)
                                    .font(.appBody)
                                Text("\(reward.visitsRequired) visits required")
                                    .font(.appCaption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }

            Section("Manage") {
                NavigationLink(value: LoyaltyRoute.customers) {
                    Label("Customers", systemImage: "person.2")
                }
                NavigationLink(value: LoyaltyRoute.stampCard) {
                    Label("Stamp Card", systemImage: "creditcard")
                }
                NavigationLink(value: LoyaltyRoute.rewards) {
                    Label("Rewards", systemImage: "gift")
                }
                NavigationLink(value: LoyaltyRoute.campaigns) {
                    Label("Campaigns", systemImage: "envelope")
                }
                NavigationLink(value: LoyaltyRoute.automations) {
                    Label("Automations", systemImage: "gearshape.2")
                }
                NavigationLink(value: LoyaltyRoute.insights) {
                    Label("Insights", systemImage: "chart.bar")
                }
                NavigationLink(value: LoyaltyRoute.customerSettings) {
                    Label("Customer Settings", systemImage: "slider.horizontal.3")
                }
            }
        }
        .navigationTitle("Loyalty")
        .refreshable { await loadProgramme() }
        .overlay {
            if isLoading { ProgressView() }
        }
        .task { await loadProgramme() }
    }

    private func loadProgramme() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let response: ProgrammeResponse = try await api.get(APIRoutes.Loyalty.programme)
            programme = response.programme
        } catch {
            print("Failed to load programme: \(error)")
        }
    }
}

private struct ProgrammeResponse: Decodable {
    let programme: LoyaltyProgramme?
}

// MARK: - Customer list

struct LoyaltyCustomersView: View {
    @Environment(APIClient.self) private var api
    @State private var customers: [LoyaltyCustomer] = []
    @State private var searchText = ""
    @State private var isLoading = true
    @State private var total = 0

    var body: some View {
        List(customers) { customer in
            NavigationLink(value: LoyaltyRoute.customerDetail(id: customer.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(customer.displayName)
                        .font(.appBody)
                    HStack {
                        Text("\(customer.visitCount) visits")
                            .font(.appSmall)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(customer.status.capitalized)
                            .font(.appSmall)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        .navigationTitle("Customers (\(total))")
        .searchable(text: $searchText, prompt: "Search customers")
        .onChange(of: searchText) { _, _ in
            Task { await loadCustomers() }
        }
        .refreshable { await loadCustomers() }
        .overlay {
            if isLoading && customers.isEmpty { ProgressView() }
            if customers.isEmpty && !isLoading {
                ContentUnavailableView(
                    "No Customers",
                    systemImage: "person.2",
                    description: Text("Loyalty customers will appear here")
                )
            }
        }
        .task { await loadCustomers() }
    }

    private func loadCustomers() async {
        isLoading = true
        defer { isLoading = false }

        var path = "\(APIRoutes.Loyalty.customers)?page=1&limit=50"
        if !searchText.isEmpty {
            path += "&search=\(searchText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? searchText)"
        }

        do {
            let response: CustomersResponse = try await api.get(path)
            customers = response.customers
            total = response.total
        } catch {
            print("Failed to load customers: \(error)")
        }
    }
}

// MARK: - Customer detail

struct LoyaltyCustomerDetailView: View {
    let customerId: String
    @Environment(APIClient.self) private var api
    @State private var history: [HistoryEntry] = []
    @State private var isStamping = false

    var body: some View {
        List {
            Section("Actions") {
                Button {
                    Task { await awardStamp() }
                } label: {
                    Label(isStamping ? "Awarding..." : "Award Stamp", systemImage: "star.circle")
                        .foregroundStyle(Theme.brandBlue)
                }
                .disabled(isStamping)
            }

            Section("History") {
                if history.isEmpty {
                    Text("No history yet")
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ForEach(history) { entry in
                        HStack {
                            Image(systemName: entry.type == "stamp" ? "star.fill" : "gift.fill")
                                .foregroundStyle(entry.type == "stamp" ? .yellow : .green)
                                .font(.caption)
                            VStack(alignment: .leading) {
                                Text(entry.type.capitalized)
                                    .font(.appBody)
                                Text(entry.date)
                                    .font(.appSmall)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Customer")
        .task { await loadHistory() }
    }

    private func loadHistory() async {
        do {
            let response: HistoryResponse = try await api.get(
                APIRoutes.Loyalty.customerHistory(customerId)
            )
            history = response.history
        } catch {
            print("Failed to load history: \(error)")
        }
    }

    private func awardStamp() async {
        isStamping = true
        defer { isStamping = false }
        do {
            try await api.send(
                APIRoutes.Loyalty.customerStamp(customerId),
                method: .post
            )
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            await loadHistory()
        } catch {
            print("Failed to stamp: \(error)")
        }
    }
}

private struct HistoryResponse: Decodable {
    let history: [HistoryEntry]
}

// MARK: - Customer segment settings

struct LoyaltyCustomerSettingsView: View {
    @Environment(APIClient.self) private var api
    @State private var segments: SegmentSettings?

    var body: some View {
        Form {
            if let segments {
                Section("Regular Customer") {
                    Stepper("Visits: \(segments.regularThreshold)", value: Binding(
                        get: { segments.regularThreshold },
                        set: { self.segments?.regularThreshold = $0 }
                    ), in: 1...50)
                }
                Section("VIP Customer") {
                    Stepper("Visits: \(segments.vipThreshold)", value: Binding(
                        get: { segments.vipThreshold },
                        set: { self.segments?.vipThreshold = $0 }
                    ), in: 1...100)
                }
                Section("Lapsed Customer") {
                    Stepper("Days: \(segments.lapsedDays)", value: Binding(
                        get: { segments.lapsedDays },
                        set: { self.segments?.lapsedDays = $0 }
                    ), in: 7...365)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Customer Settings")
        .task { await loadSegments() }
    }

    private func loadSegments() async {
        do {
            segments = try await api.get(APIRoutes.Loyalty.segments)
        } catch {
            print("Failed to load segments: \(error)")
        }
    }
}

struct SegmentSettings: Decodable {
    var regularThreshold: Int
    var vipThreshold: Int
    var lapsedDays: Int
}

// MARK: - Insights

struct LoyaltyInsightsView: View {
    @Environment(APIClient.self) private var api
    @State private var stats: LoyaltyInsightsStats?
    @State private var selectedPeriod = "30d"

    let periods = ["7d", "30d", "90d"]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Period picker
                Picker("Period", selection: $selectedPeriod) {
                    Text("7 days").tag("7d")
                    Text("30 days").tag("30d")
                    Text("90 days").tag("90d")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if let stats {
                    LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
                        StatCard(title: "New Customers", value: "\(stats.newCustomers)", icon: "person.badge.plus")
                        StatCard(title: "Stamps Given", value: "\(stats.stampsGiven)", icon: "star.circle")
                        StatCard(title: "Rewards Redeemed", value: "\(stats.rewardsRedeemed)", icon: "gift")
                        StatCard(title: "Active Passes", value: "\(stats.activePassHolders)", icon: "wallet.pass")
                    }
                    .padding(.horizontal, 16)
                } else {
                    ProgressView()
                        .padding(40)
                }
            }
            .padding(.top, 16)
        }
        .navigationTitle("Insights")
        .onChange(of: selectedPeriod) { _, _ in Task { await loadInsights() } }
        .task { await loadInsights() }
    }

    private func loadInsights() async {
        do {
            let response: InsightsResponse = try await api.get(
                "\(APIRoutes.Loyalty.insights)?period=\(selectedPeriod)"
            )
            stats = response.stats
        } catch {
            print("Failed to load insights: \(error)")
        }
    }
}

private struct InsightsResponse: Decodable {
    let stats: LoyaltyInsightsStats
}

private struct StatCard: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Theme.brandBlue)
            Text(value)
                .font(.app(24, weight: .bold))
            Text(title)
                .font(.appSmall)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.backgroundSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Rewards

struct LoyaltyRewardsView: View {
    @Environment(APIClient.self) private var api

    var body: some View {
        Text("Reward Configuration")
            .navigationTitle("Rewards")
        // TODO: Reward CRUD
    }
}

// MARK: - Stamp Card

struct LoyaltyStampCardView: View {
    var body: some View {
        Text("Stamp Card Editor")
            .navigationTitle("Stamp Card")
        // TODO: Visits count, reward tiers, pass appearance (colours, logo, cover)
    }
}

// MARK: - Campaigns

struct LoyaltyCampaignsView: View {
    @Environment(APIClient.self) private var api

    var body: some View {
        Text("Email Campaigns")
            .navigationTitle("Campaigns")
        // TODO: Campaign list and builder
    }
}

// MARK: - Automations

struct LoyaltyAutomationsView: View {
    @Environment(APIClient.self) private var api
    @State private var automations: [AutomationItem] = []

    var body: some View {
        List(automations) { automation in
            NavigationLink(value: LoyaltyRoute.automationDetail(type: automation.type)) {
                HStack {
                    Image(systemName: iconForType(automation.type))
                        .foregroundStyle(Theme.brandBlue)
                        .frame(width: 30)
                    VStack(alignment: .leading) {
                        Text(automation.type.capitalized)
                            .font(.appBody)
                        Text(automation.enabled ? "Enabled" : "Disabled")
                            .font(.appSmall)
                            .foregroundStyle(automation.enabled ? .green : Theme.textSecondary)
                    }
                    Spacer()
                    Toggle("", isOn: .constant(automation.enabled))
                        .labelsHidden()
                        .allowsHitTesting(false)
                }
            }
        }
        .navigationTitle("Automations")
        .task { await loadAutomations() }
    }

    private func loadAutomations() async {
        do {
            automations = try await api.get(APIRoutes.Loyalty.automations)
        } catch {
            print("Failed to load automations: \(error)")
        }
    }

    private func iconForType(_ type: String) -> String {
        switch type {
        case "welcome": "hand.wave"
        case "birthday": "birthday.cake"
        case "winback": "arrow.uturn.backward"
        case "review": "star.bubble"
        default: "gearshape"
        }
    }
}

// MARK: - Automation detail

struct LoyaltyAutomationDetailView: View {
    let automationType: String
    @Environment(APIClient.self) private var api
    @State private var isEnabled = false
    @State private var isSaving = false

    var body: some View {
        Form {
            Section {
                Toggle("Enabled", isOn: $isEnabled)
                    .onChange(of: isEnabled) { _, newValue in
                        Task { await toggleAutomation(newValue) }
                    }
            }

            Section("About") {
                Text(descriptionForType(automationType))
                    .font(.appBody)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .navigationTitle(automationType.capitalized)
    }

    private func toggleAutomation(_ enabled: Bool) async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await api.send(
                APIRoutes.Loyalty.automations,
                method: .put,
                body: AutomationToggle(type: automationType, enabled: enabled)
            )
        } catch {
            isEnabled.toggle() // Revert on failure
            print("Failed to toggle automation: \(error)")
        }
    }

    private func descriptionForType(_ type: String) -> String {
        switch type {
        case "welcome": "Automatically send a welcome message when a new customer joins your loyalty programme."
        case "birthday": "Send a birthday greeting with a special offer on your customer's birthday."
        case "winback": "Re-engage lapsed customers with a special offer to bring them back."
        case "review": "Ask customers for a review after they redeem a reward."
        default: "Configure this automation."
        }
    }
}

private struct AutomationToggle: Encodable {
    let type: String
    let enabled: Bool
}
