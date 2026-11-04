import SwiftUI

// MARK: - Dashboard types

struct DashboardStats: Decodable {
    let tapsToday: Int
    let activeDevices: Int
    let loyaltyMembers: Int
    let pendingFeedback: Int
}

struct ActivityItem: Decodable, Identifiable {
    let id: String
    let type: String
    let source: String
    let deviceId: String
    let timestamp: String
}

// MARK: - Profile home / dashboard

struct ProfileHomeView: View {
    @Environment(APIClient.self) private var api
    @State private var stats: DashboardStats?
    @State private var activity: [ActivityItem] = []

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Stats grid
                if let stats {
                    LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
                        DashboardStatCard(title: "Taps Today", value: "\(stats.tapsToday)", icon: "hand.tap", color: Theme.brandBlue)
                        DashboardStatCard(title: "Active Devices", value: "\(stats.activeDevices)", icon: "wave.3.right", color: .green)
                        DashboardStatCard(title: "Loyalty Members", value: "\(stats.loyaltyMembers)", icon: "person.2", color: .purple)
                        DashboardStatCard(title: "Pending Feedback", value: "\(stats.pendingFeedback)", icon: "bubble.left", color: .orange)
                    }
                } else {
                    LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Theme.backgroundSecondary)
                                .frame(height: 100)
                                .overlay(ProgressView())
                        }
                    }
                }

                // Recent activity
                if !activity.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Recent Activity")
                            .font(.appSubheadline)
                            .padding(.horizontal, 4)

                        ForEach(activity.prefix(5)) { item in
                            HStack {
                                Image(systemName: "hand.tap")
                                    .foregroundStyle(Theme.brandBlue)
                                    .frame(width: 24)
                                VStack(alignment: .leading) {
                                    Text(item.type.capitalized)
                                        .font(.appBody)
                                    Text(item.timestamp)
                                        .font(.appSmall)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Text(item.source)
                                    .font(.appSmall)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .padding(12)
                            .background(Theme.backgroundSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
            .padding(16)

            // Navigation sections
            List {
                Section("Business") {
                    NavigationLink(value: ProfileRoute.profile) {
                        Label("Profile", systemImage: "person.circle")
                    }
                    NavigationLink(value: ProfileRoute.design) {
                        Label("Design", systemImage: "paintbrush")
                    }
                    NavigationLink(value: ProfileRoute.locations) {
                        Label("Locations", systemImage: "mappin.and.ellipse")
                    }
                    NavigationLink(value: ProfileRoute.experiences) {
                        Label("Experiences", systemImage: "sparkles.rectangle.stack")
                    }
                }

                Section("Hardware") {
                    NavigationLink(value: ProfileRoute.devices) {
                        Label("Devices", systemImage: "wave.3.right")
                    }
                    NavigationLink(value: ProfileRoute.wifi) {
                        Label("Wi-Fi", systemImage: "wifi")
                    }
                }

                Section("Reviews") {
                    NavigationLink(value: ProfileRoute.reviews) {
                        Label("All Reviews", systemImage: "star.bubble")
                    }
                    NavigationLink(value: ProfileRoute.reviewInbox) {
                        Label("Inbox", systemImage: "tray")
                    }
                }

                Section("Team") {
                    NavigationLink(value: ProfileRoute.team) {
                        Label("Team Members", systemImage: "person.3")
                    }
                }

                Section {
                    NavigationLink(value: ProfileRoute.support) {
                        Label("Support", systemImage: "questionmark.circle")
                    }
                    NavigationLink(value: ProfileRoute.settings) {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollDisabled(true)
            .frame(height: 550) // Fixed height since scrolling is disabled
        }
        .navigationTitle("Profile")
        .refreshable {
            await loadStats()
            await loadActivity()
        }
        .task {
            async let s: () = loadStats()
            async let a: () = loadActivity()
            _ = await (s, a)
        }
    }

    private func loadStats() async {
        do {
            stats = try await api.get(APIRoutes.Home.stats)
        } catch {
            print("Failed to load stats: \(error)")
        }
    }

    private func loadActivity() async {
        do {
            let response: ActivityResponse = try await api.get(APIRoutes.Home.activity)
            activity = response.activity
        } catch {
            print("Failed to load activity: \(error)")
        }
    }
}

private struct ActivityResponse: Decodable {
    let activity: [ActivityItem]
}

private struct DashboardStatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
            Text(value)
                .font(.app(28, weight: .bold))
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

// MARK: - Placeholder views (to be fleshed out per-screen)

struct ProfileEditView: View {
    var body: some View {
        Text("Edit Profile").navigationTitle("Profile")
        // TODO: Business name, description, contact info
    }
}

struct DesignEditorView: View {
    var body: some View {
        Text("Branding Editor").navigationTitle("Design")
        // TODO: Colors, logo, cover, background style, button tint
    }
}

struct DevicesListView: View {
    var body: some View {
        Text("Devices").navigationTitle("Devices")
        // TODO: Device list from /api/devices
    }
}

struct DeviceDetailView: View {
    let publicId: String
    var body: some View {
        Text("Device: \(publicId)").navigationTitle("Device")
        // TODO: Rename, view stats
    }
}

struct ExperiencesListView: View {
    var body: some View {
        Text("Experiences").navigationTitle("Experiences")
    }
}

struct ExperienceLinksView: View {
    var body: some View {
        Text("Experience Links").navigationTitle("Links")
    }
}

struct LocationsView: View {
    var body: some View {
        Text("Locations").navigationTitle("Locations")
        // TODO: Location list from /api/locations
    }
}

struct ReviewsListView: View {
    var body: some View {
        Text("Reviews").navigationTitle("Reviews")
        // TODO: Review list from /api/reviews
    }
}

struct ReviewDetailView: View {
    let reviewId: String
    var body: some View {
        Text("Review: \(reviewId)").navigationTitle("Review")
    }
}

struct ReviewInboxView: View {
    var body: some View {
        Text("Review Inbox").navigationTitle("Inbox")
    }
}

struct SettingsView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        List {
            Section {
                NavigationLink(value: ProfileRoute.deleteAccount) {
                    Label("Delete Account", systemImage: "trash")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button("Sign Out") {
                    // TODO: Clerk sign out + clear session
                    session.clearSession()
                    GuestSessionManager.clearToken()
                }
                .foregroundStyle(.red)
            }
        }
        .navigationTitle("Settings")
    }
}

struct DeleteAccountView: View {
    @Environment(APIClient.self) private var api
    @State private var confirmText = ""
    @State private var isDeleting = false

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundStyle(.red)

            Text("This action is permanent and cannot be undone.")
                .font(.appBody)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)

            TextField("Type DELETE MY ACCOUNT", text: $confirmText)
                .textInputAutocapitalization(.characters)
                .padding(12)
                .background(Theme.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            Button("Delete My Account") {
                Task { await deleteAccount() }
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(confirmText == "DELETE MY ACCOUNT" ? .red : .gray)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .disabled(confirmText != "DELETE MY ACCOUNT" || isDeleting)

            Spacer()
        }
        .padding(24)
        .navigationTitle("Delete Account")
    }

    private func deleteAccount() async {
        isDeleting = true
        do {
            try await api.send(
                APIRoutes.Account.delete,
                method: .post,
                body: DeleteConfirmation(confirmation: "DELETE MY ACCOUNT")
            )
            // TODO: Sign out and return to onboarding
        } catch {
            print("Failed to delete account: \(error)")
        }
        isDeleting = false
    }
}

private struct DeleteConfirmation: Encodable {
    let confirmation: String
}

struct TeamView: View {
    var body: some View {
        Text("Team").navigationTitle("Team")
        // TODO: Member list, invite, role management via /api/team/invites
    }
}

struct SupportView: View {
    var body: some View {
        Text("Support").navigationTitle("Support")
        // TODO: Ticket list, create, reply via /api/support/tickets
    }
}

struct WifiSettingsView: View {
    var body: some View {
        Text("Wi-Fi Settings").navigationTitle("Wi-Fi")
    }
}
