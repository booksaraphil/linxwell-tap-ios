import SwiftUI

struct WifiConnectView: View {
    let publicId: String

    @State private var credentials: WifiCredentials?
    @State private var loadError = false
    @State private var wifiService = WifiService()

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            switch wifiService.state {
            case .connected:
                connectedView
            default:
                mainView
            }

            Spacer()

            // Powered by Linxwell
            Text("Powered by Linxwell")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .task {
            await loadCredentials()
        }
    }

    // MARK: - Main view (loading / ready / error)

    @ViewBuilder
    private var mainView: some View {
        VStack(spacing: 24) {
            // Wi-Fi icon
            ZStack {
                Circle()
                    .fill(Color(hex: 0x3098E8).opacity(0.1))
                    .frame(width: 80, height: 80)
                Image(systemName: "wifi")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(Color(hex: 0x3098E8))
            }

            if let credentials {
                VStack(spacing: 8) {
                    Text("Guest Wi-Fi")
                        .font(.title2.bold())
                        .foregroundStyle(.primary)
                    Text(credentials.ssid)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }

                connectButton
            } else if loadError {
                VStack(spacing: 12) {
                    Text("Couldn't load Wi-Fi details")
                        .font(.body)
                        .foregroundStyle(.secondary)
                    Button("Try Again") {
                        Task { await loadCredentials() }
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color(hex: 0x3098E8))
                }
            } else {
                ProgressView()
                    .tint(Color(hex: 0x3098E8))
                Text("Loading Wi-Fi details...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Connect button

    @ViewBuilder
    private var connectButton: some View {
        Button {
            guard let credentials else { return }
            Task {
                await wifiService.connect(
                    ssid: credentials.ssid,
                    security: credentials.securityType,
                    password: credentials.password
                )
            }
        } label: {
            Group {
                if wifiService.state == .connecting {
                    ProgressView()
                        .tint(.white)
                } else {
                    Label("Connect to Wi-Fi", systemImage: "wifi")
                        .font(.body.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color(hex: 0x3098E8))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .disabled(wifiService.state == .connecting)

        if case .failed(let message) = wifiService.state {
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Connected view

    private var connectedView: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.1))
                    .frame(width: 80, height: 80)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.green)
            }

            VStack(spacing: 6) {
                Text("Connected!")
                    .font(.title2.bold())
                    .foregroundStyle(.primary)
                if let ssid = credentials?.ssid {
                    Text("You're now on \(ssid)")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Data loading

    private func loadCredentials() async {
        loadError = false
        do {
            credentials = try await fetchWifiCredentials(publicId: publicId)
        } catch {
            loadError = true
        }
    }
}

// Color extension (duplicated from main app to keep clip self-contained)
private extension Color {
    init(hex: UInt, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
