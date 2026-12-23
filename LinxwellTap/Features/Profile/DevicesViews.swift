import SwiftUI

// MARK: - Models (use-devices.ts)

struct DeviceItem: Decodable, Identifiable, Hashable {
    struct Experience: Decodable, Hashable {
        var mode: String?
        var actionType: String?
        var reviewUrl: String?
        var isActive: Bool?
    }

    var publicId: String
    var name: String?
    var locationLabel: String?
    var status: String
    var configured: Bool?
    var experience: Experience?

    var id: String { publicId }
}

private struct DevicesResponse: Decodable { let devices: [DeviceItem] }
private struct DeviceUpdateBody: Encodable { var name: String?; var locationLabel: String? }

private extension APIClient {
    /// The current location's Taps, plus any not given a location yet: they would otherwise
    /// not be listed anywhere.
    func devices() async throws -> [DeviceItem] {
        async let here: DevicesResponse = get(APIRoutes.Devices.list)
        async let all: DevicesResponse = get("\(APIRoutes.Devices.list)?locationId=") // blank: every location
        let (assigned, account) = try await (here.devices, all.devices)
        let ids = Set(assigned.map(\.id))
        return assigned + account.filter { $0.configured == false && !ids.contains($0.id) }
    }
}

// MARK: - Guest gate (components/ui/GuestGate.tsx)

/// Placeholder shown to guests on features that need an account.
struct GuestGate: View {
    let title: String
    var description: String?
    var ctaLabel = "Sign in to unlock"
    @State private var showSignIn = false

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "lock")
        } description: {
            if let description { Text(description) }
        } actions: {
            Button(ctaLabel) { showSignIn = true }.buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $showSignIn) { GuestSignInSheet() }
    }
}

// MARK: - Devices list ((profile-stack)/devices/index.tsx)

struct DevicesListView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    @State private var devices: [DeviceItem] = []
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?

    var body: some View {
        if session.isGuest {
            GuestGate(title: "Sign in to manage devices", description: "Create an account to set up and manage your NFC devices.")
                .navigationTitle(t("tapMobile.devices.headerTitle"))
        } else {
            list
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(devices) { device in
                    NavigationLink(value: ProfileRoute.deviceDetail(publicId: device.publicId)) {
                        HStack(spacing: 12) {
                            IconTile(systemImage: "wave.3.right", size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name?.nilIfBlank ?? device.publicId).font(.subheadline.weight(.medium))
                                if let location = device.locationLabel?.nilIfBlank {
                                    Text(location).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            StatusPill(label: device.status, variant: device.status == "active" ? .active : .inactive)
                        }
                    }
                }
            } footer: {
                if !devices.isEmpty { Text(t("tapMobile.devices.deviceCount", ["count": devices.count])) }
            }
        }
        .navigationTitle(t("tapMobile.devices.headerTitle"))
        .toolbar {
            if !devices.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { router.isDevicePairPresented = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(t("tapMobile.devices.pairFabAccessibility"))
                }
            }
        }
        .overlay {
            if hasLoaded && devices.isEmpty {
                ContentUnavailableView {
                    Label(t("tapMobile.devices.emptyTitle"), systemImage: "wave.3.right")
                } description: { Text(t("tapMobile.devices.emptyBody")) } actions: {
                    Button(t("tapMobile.devices.pairFirstButton")) { router.isDevicePairPresented = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: loadError) { await load() }
        .refreshable { await load() }
        .task(id: session.tenantId) { await load() }
        .onChange(of: router.isDevicePairPresented) { _, presented in if !presented { Task { await load() } } }
    }

    private func load() async {
        guard session.hasTenant else { hasLoaded = true; return }
        isLoading = true
        defer { isLoading = false }
        do {
            devices = try await api.devices()
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }
}

// MARK: - Device detail ((profile-stack)/devices/[publicId].tsx)

struct DeviceDetailView: View {
    let publicId: String

    @Environment(APIClient.self) private var api
    @Environment(AppRouter.self) private var router

    @State private var device: DeviceItem?
    @State private var hasLoaded = false
    @State private var showRename = false
    @State private var newName = ""
    @State private var isRenaming = false
    @State private var notice: (title: String, body: String)?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let device {
                details(device)
            } else if hasLoaded {
                ContentUnavailableView("Device not found", systemImage: "wave.3.right")
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .navigationTitle(device?.name?.nilIfBlank ?? publicId)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert(t("tapMobile.deviceDetail.renameAlertTitle"), isPresented: $showRename) {
            TextField(t("tapMobile.deviceDetail.nameLabel"), text: $newName)
            Button(t("mobile.common.cancel"), role: .cancel) {}
            Button(t("tapMobile.deviceDetail.renameConfirm")) { Task { await rename() } }
        } message: { Text(t("tapMobile.deviceDetail.renameAlertBody")) }
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice?.body ?? "") }
        .errorAlert($errorMessage)
    }

    private func details(_ device: DeviceItem) -> some View {
        let status: (String, StatusVariant) = switch device.status {
        case "active": (t("tapMobile.deviceDetail.statusActive"), .active)
        case "disabled": (t("tapMobile.deviceDetail.statusDisabled"), .inactive)
        default: (device.status.nilIfBlank ?? t("tapMobile.deviceDetail.statusUnknown"), .warning)
        }
        return List {
            Section {
                HStack { Spacer(); StatusPill(label: status.0, variant: status.1); Spacer() }
                    .listRowBackground(Color.clear)
            }
            Section {
                if let name = device.name?.nilIfBlank { LabeledContent(t("tapMobile.deviceDetail.nameLabel"), value: name) }
                if let location = device.locationLabel?.nilIfBlank { LabeledContent(t("tapMobile.deviceDetail.locationLabel"), value: location) }
                LabeledContent(t("tapMobile.deviceDetail.deviceIdLabel"), value: device.publicId).textSelection(.enabled)
                LabeledContent(t("tapMobile.deviceDetail.configuredLabel"),
                               value: device.configured == true ? t("tapMobile.deviceDetail.configuredYes") : t("tapMobile.deviceDetail.configuredNo"))
            }
            Section(t("tapMobile.deviceDetail.assignedExperienceSection")) {
                if let experience = device.experience {
                    Text(experience.mode == "page" ? t("tapMobile.deviceDetail.pageModeLabel") : (experience.mode ?? ""))
                    if let type = experience.actionType {
                        Text(type.replacingOccurrences(of: "_", with: " ").capitalizedFirst).foregroundStyle(.secondary)
                    }
                } else {
                    Text(t("tapMobile.deviceDetail.noExperienceAssigned")).foregroundStyle(.secondary)
                }
            }
            Section {
                Button(t("tapMobile.deviceDetail.renameButton")) {
                    newName = device.name ?? ""
                    showRename = true
                }
                .disabled(isRenaming)
                Button(t("tapMobile.deviceDetail.manageExperiencesButton")) { router.profilePath.append(.experiences) }
                if device.status == "active" {
                    // The API can't deactivate devices yet (RN shows the same notice).
                    Button(t("tapMobile.deviceDetail.deactivateButton"), role: .destructive) {
                        notice = (t("tapMobile.deviceDetail.notAvailableTitle"), t("tapMobile.deviceDetail.notAvailableBody"))
                    }
                }
            }
        }
    }

    private func load() async {
        device = (try? await api.devices())?.first { $0.publicId == publicId }
        hasLoaded = true
    }

    private func rename() async {
        guard let name = newName.nilIfBlank else { return }
        isRenaming = true
        defer { isRenaming = false }
        do {
            try await api.send("/api/devices/\(publicId)", method: .patch, body: DeviceUpdateBody(name: name))
            await load()
            notice = (t("tapMobile.deviceDetail.renamedTitle"), t("tapMobile.deviceDetail.renamedBody"))
        } catch {
            errorMessage = t("tapMobile.deviceDetail.errorRenameBody")
        }
    }
}

// MARK: - Device pairing modal (app/device-pair.tsx)

/// Generates a kiosk pairing code (with countdown) and pairs this phone as a scanner.
struct DevicePairView: View {
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    private struct PairResult: Decodable {
        let pairingCode: String
        let expiresAt: String
        let deviceName: String?
    }
    private struct PairBody: Encodable { let deviceName: String }

    @State private var result: PairResult?
    @State private var isPairing = false
    @State private var pairError: String?
    @State private var phoneStatus: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let result {
                        codeView(result)
                    } else if isPairing {
                        ProgressView().controlSize(.large).padding(.top, 60)
                    } else if let pairError {
                        ContentUnavailableView {
                            Label(t("tapMobile.devicePair.errorTitle"), systemImage: "exclamationmark.triangle")
                        } description: { Text(pairError) } actions: {
                            Button(t("mobile.common.retry")) { Task { await generateCode() } }.buttonStyle(.borderedProminent)
                        }
                    }
                    if let phoneStatus {
                        Label(phoneStatus, systemImage: "iphone").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(24)
            }
            .navigationTitle(t("tapMobile.devicePair.headerTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.close")) { dismiss() } } }
        }
        .task {
            async let phone: Void = pairPhone()
            async let code: Void = generateCode()
            _ = await (phone, code)
        }
    }

    private func codeView(_ result: PairResult) -> some View {
        VStack(spacing: 20) {
            Text(t("tapMobile.devicePair.enterCodePrompt")).multilineTextAlignment(.center).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(Array(result.pairingCode.enumerated()), id: \.offset) { _, digit in
                    Text(String(digit))
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .frame(width: 44, height: 56)
                        .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(result.pairingCode.map(String.init).joined(separator: " "))

            // Live countdown to `expiresAt`.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int((Formatting.date(from: result.expiresAt) ?? .now).timeIntervalSince(context.date)))
                if remaining == 0 {
                    Button(t("tapMobile.devicePair.generateNewCode")) { Task { await generateCode() } }
                        .buttonStyle(.borderedProminent)
                } else {
                    Text(t("tapMobile.devicePair.expiresIn", ["time": String(format: "%d:%02d", remaining / 60, remaining % 60)]))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(t("tapMobile.devicePair.howItWorksTitle")).font(.subheadline.bold())
                Text(t("tapMobile.devicePair.howItWorksBody")).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func generateCode() async {
        result = nil
        pairError = nil
        isPairing = true
        defer { isPairing = false }
        do {
            result = try await api.post(APIRoutes.Scanner.pair, body: PairBody(deviceName: "Kiosk Scanner"))
        } catch {
            pairError = error.localizedDescription
        }
    }

    private func pairPhone() async {
        phoneStatus = t("tapMobile.devicePair.mobileStatusPairing")
        do {
            try await api.pairThisPhone()
            phoneStatus = t("tapMobile.devicePair.mobileStatusPaired")
        } catch {
            phoneStatus = nil
        }
    }
}
