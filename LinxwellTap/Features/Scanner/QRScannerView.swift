import SwiftUI
import AVFoundation
import UIKit

/// QR code scanner — replaces expo-camera scanner.tsx.
///
/// Uses AVFoundation for native camera access. Scans for QR codes
/// matching the format: https://linxwell.co.uk/l/c/{32-hex-public-id}
struct QRScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(APIClient.self) private var api
    @State private var scanState: ScanState = .scanning
    /// What the camera read, to look at the card again after a change.
    @State private var code = ""
    @State private var isWorking = false
    @State private var use: RewardUse?
    /// The answer was lost: trying again keeps the same request, so the reward is used once.
    @State private var lostUse: RewardUse?
    @State private var cameraPermission: AVAuthorizationStatus = .notDetermined

    var body: some View {
        ZStack {
            // Camera layer
            if cameraPermission == .authorized {
                CameraPreview(onQRScanned: handleScan)
                    .ignoresSafeArea()
            }

            // Content overlay
            switch cameraPermission {
            case .notDetermined:
                permissionPromptView
            case .denied, .restricted:
                permissionDeniedView
            case .authorized:
                scanOverlay
            @unknown default:
                EmptyView()
            }
        }
        .background(Color.black)
        .task { checkPermission() }
        .alert(cardText("useTitle", "Use this reward?"), isPresented: shown($use), presenting: use) { use in
            Button(cardText("use", "Use reward")) { Task { await redeem(use) } }
            Button(t("mobile.common.cancel"), role: .cancel) {}
        } message: { use in
            Text(cardText("useBody", "{{reward}} for {{name}}. This can't be undone.", ["reward": use.reward.rewardName, "name": use.card.displayName]))
        }
        .alert(cardText("lostTitle", "No answer"), isPresented: shown($lostUse), presenting: lostUse) { use in
            Button(cardText("tryAgain", "Try again")) { Task { await redeem(use) } }
            Button(t("mobile.common.close"), role: .cancel) { scanState = .scanning }
        } message: { _ in
            Text(cardText("lostBody", "We couldn't tell whether the reward was used. Try again: it's only ever used once."))
        }
    }

    private func shown<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }

    // MARK: - Permission views

    private var permissionPromptView: some View {
        VStack(spacing: 24) {
            Image(systemName: "camera")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Camera Access Required")
                .font(.appHeadline)
                .foregroundStyle(.white)
            Text("We need camera access to scan loyalty QR codes")
                .font(.appBody)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Allow Camera") {
                Task { await requestPermission() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 40)

            Button("Go Back") { dismiss() }
                .font(.appCaption)
                .foregroundStyle(.secondary)
        }
        .padding(32)
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 24) {
            Image(systemName: "camera.badge.ellipsis")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Camera Access Denied")
                .font(.appHeadline)
                .foregroundStyle(.white)
            Text("Enable camera access in Settings to scan QR codes")
                .font(.appBody)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 40)

            Button("Go Back") { dismiss() }
                .font(.appCaption)
                .foregroundStyle(.secondary)
        }
        .padding(32)
    }

    // MARK: - Scan overlay

    @ViewBuilder
    private var scanOverlay: some View {
        // Top bar
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.bold())
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.5))
                        .clipShape(Circle())
                }
                Text("Scan QR Code")
                    .font(.appSubheadline)
                    .foregroundStyle(.white)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()
        }

        // Scan states
        switch scanState {
        case .scanning:
            // Frame guide
            VStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 24)
                    .stroke(.white.opacity(0.5), lineWidth: 2)
                    .frame(width: 250, height: 250)
                Text("Point at a loyalty QR code")
                    .font(.appCaption)
                    .foregroundStyle(.white.opacity(0.7))
            }

        case .loading:
            overlayCard {
                ProgressView()
                    .tint(.white)
                Text("Looking up...")
                    .font(.appBody)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
            }

        case .result(let result):
            ScanResultCard(
                result: result,
                isWorking: isWorking,
                onAward: { Task { await awardStamp(result) } },
                onUse: { use = RewardUse(card: result, reward: $0) },
                onDismiss: { scanState = .scanning }
            )

        case .done(let done):
            ScanDoneCard(
                done: done,
                onBack: done.now.map { card in { scanState = .result(card) } },
                onScanAnother: { scanState = .scanning }
            )

        case .error(let message):
            overlayCard {
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: 36))
                    .foregroundStyle(.red)
                Text("Scan Error")
                    .font(.appBody)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                Text(message)
                    .font(.appCaption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Try Again") { scanState = .scanning }
                    .font(.appBody)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 12)
                    .background(Color(uiColor: .systemGray5))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func overlayCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                content()
            }
            .padding(24)
            .background(Color(uiColor: .systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 24)
        }
    }

    // MARK: - Actions

    private func checkPermission() {
        cameraPermission = AVCaptureDevice.authorizationStatus(for: .video)
    }

    private func requestPermission() async {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        cameraPermission = granted ? .authorized : .denied
    }

    private func handleScan(_ code: String) {
        guard case .scanning = scanState else { return }
        self.code = code
        scanState = .loading

        // Haptic feedback
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        guard loyaltyPublicId(fromQRCode: code) != nil else {
            scanState = .error("Invalid QR code")
            return
        }
        Task {
            do {
                scanState = .result(try await api.scanLoyaltyCard(code))
            } catch {
                scanState = .error(error.localizedDescription)
            }
        }
    }

    private func awardStamp(_ card: ScanResult) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.awardStamp(publicId: card.publicId)
            await finish(card, usedReward: nil)
        } catch let error as APIError where (400..<500).contains(error.statusCode ?? 0) {
            scanState = .error(error.localizedDescription)
        } catch {
            scanState = .error(cardText("scanUnknown", "We couldn't tell whether the stamp was added. Scan the card again and check their stamps before you add another."))
        }
    }

    private func redeem(_ use: RewardUse) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch try await api.redeemScannedReward(use.reward.id, publicId: use.card.publicId, requestId: use.requestId) {
            case .used: await finish(use.card, usedReward: use.reward.rewardName)
            case .noneReady: scanState = .error(cardText("noneReady", "This reward isn't ready any more. It may have been used on another phone."))
            case .removed: scanState = .error(cardText("rewardGone", "They don't have this reward any more."))
            }
        } catch let error as APIError where (400..<500).contains(error.statusCode ?? 0) {
            scanState = .error(error.localizedDescription)
        } catch {
            lostUse = use
        }
    }

    /// The card is read again for the new numbers; without them it still says what was done.
    private func finish(_ card: ScanResult, usedReward: String?) async {
        let now = try? await api.scanLoyaltyCard(code)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        scanState = .done(ScanDone(name: card.displayName, usedReward: usedReward, readyBefore: card.readyCount, now: now))
    }
}

// MARK: - Scan state

private enum ScanState {
    case scanning
    case loading
    case result(ScanResult)
    case done(ScanDone)
    case error(String)
}

// MARK: - Types

struct ScanResult: Decodable {
    let publicId: String
    let displayName: String
    let programmeName: String
    /// While stamps are off there are none to show or add; rewards they've earned can still be used.
    let stampsEnabled: Bool?
    let stampsMessage: String?
    /// Where they are on the card.
    let tripStamps: Int?
    let tripLength: Int?
    let rewards: [LoyaltyRewardBalance]?

    var stampsOn: Bool { stampsEnabled ?? true }
    var ready: [LoyaltyRewardBalance] { (rewards ?? []).filter { $0.available > 0 } }
    var readyCount: Int { ready.reduce(0) { $0 + $1.available } }
    /// The nearest one still to earn on this card.
    var next: LoyaltyRewardBalance? {
        (rewards ?? []).filter { $0.onCard != false && $0.earnedThisTrip != true }.min { $0.visitsRequired < $1.visitsRequired }
    }
}

private struct RewardUse {
    let card: ScanResult
    let reward: LoyaltyRewardBalance
    let requestId = UUID().uuidString.lowercased()
}

private struct ScanDone {
    let name: String
    /// Nil after a stamp.
    let usedReward: String?
    let readyBefore: Int
    /// Nil when the card couldn't be read again.
    let now: ScanResult?

    var earnedOne: Bool { usedReward == nil && (now?.readyCount ?? 0) > readyBefore }
}

// MARK: - Result cards

/// A dark card over the camera. Scrolls when it doesn't fit: large text, or many rewards.
private struct ScanCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                content.padding(24)
                ScrollView { content.padding(24) }
            }
            .background(Color(uiColor: .systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 24)
            .padding(.vertical, 72)
        }
        // Over the camera it's always dark, whatever the phone is set to.
        .environment(\.colorScheme, .dark)
    }
}

private struct ScanButtonStyle: ButtonStyle {
    var isMain = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .font(.appCaption.weight(isMain ? .bold : .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 8)
            .background(isMain ? Theme.brandBlue : Color(uiColor: .systemGray3))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .opacity(!isEnabled ? 0.5 : configuration.isPressed ? 0.7 : 1)
    }
}

private struct ScanResultCard: View {
    let result: ScanResult
    let isWorking: Bool
    let onAward: () -> Void
    let onUse: (LoyaltyRewardBalance) -> Void
    let onDismiss: () -> Void

    var body: some View {
        ScanCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(result.displayName).font(.appBody.weight(.bold))
                Text(result.programmeName).font(.appCaption).foregroundStyle(.secondary)

                if result.stampsOn { stamps } else if let message = result.stampsMessage { Text(message).font(.appCaption) }

                ForEach(result.ready) { reward in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(reward.available > 1 ? "\(reward.rewardName) × \(reward.available)" : reward.rewardName).font(.appCaption.weight(.bold))
                        Button(cardText("use", "Use reward")) { onUse(reward) }
                            .buttonStyle(ScanButtonStyle())
                            .accessibilityLabel(cardText("useA11y", "Use reward: {{reward}}", ["reward": reward.rewardName]))
                    }
                }
                if !result.stampsOn, result.ready.isEmpty {
                    Text(cardText("noRewards", "No rewards to use right now.")).font(.appCaption).foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button(t("mobile.common.cancel")) { onDismiss() }.buttonStyle(ScanButtonStyle())
                    if result.stampsOn {
                        Button(t("tapMobile.customerDetail.addStamp")) { onAward() }.buttonStyle(ScanButtonStyle(isMain: true))
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(isWorking)
            .overlay { if isWorking { ProgressView().controlSize(.large) } }
        }
    }

    @ViewBuilder
    private var stamps: some View {
        if let length = result.tripLength, length > 0 {
            let count = result.tripStamps ?? 0
            VStack(alignment: .leading, spacing: 6) {
                Text(onCardText(count, of: length)).font(.appCaption).monospacedDigit()
                ProgressView(value: min(Double(count) / Double(length), 1)).tint(Theme.brandBlue).accessibilityHidden(true)
                if let next = result.next {
                    Text("\(next.rewardName) · \(stampsText(next.visitsRequired))").font(.appSmall).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct ScanDoneCard: View {
    let done: ScanDone
    let onBack: (() -> Void)?
    let onScanAnother: () -> Void

    var body: some View {
        ScanCard {
            VStack(spacing: 12) {
                Image(systemName: done.usedReward == nil ? "star.fill" : "gift.fill")
                    .font(.system(size: 36)).foregroundStyle(.yellow).accessibilityHidden(true)
                Text(done.usedReward == nil ? t("tapMobile.customerDetail.stampedTitle") : cardText("usedTitle", "Reward used")).font(.appHeadline)
                Text(detail).font(.appCaption).multilineTextAlignment(.center)
                if done.earnedOne {
                    Text(cardText("earnedOne", "They have a reward ready to use.")).font(.appCaption.weight(.bold)).foregroundStyle(.green)
                        .multilineTextAlignment(.center)
                }
                if let onBack { Button(cardText("backToCard", "Back to their card")) { onBack() }.buttonStyle(ScanButtonStyle()) }
                Button(cardText("scanAnother", "Scan another")) { onScanAnother() }.buttonStyle(ScanButtonStyle(isMain: true))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var detail: String {
        if let reward = done.usedReward { return cardText("usedFor", "{{reward}} for {{name}}", ["reward": reward, "name": done.name]) }
        return stampedText(name: done.name, tripStamps: done.now?.tripStamps, tripLength: done.now?.tripLength)
    }
}

// MARK: - Camera preview (AVFoundation UIViewRepresentable)

struct CameraPreview: UIViewRepresentable {
    let onQRScanned: (String) -> Void

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.onQRScanned = onQRScanned
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        uiView.onQRScanned = onQRScanned
    }
}

class CameraPreviewUIView: UIView, AVCaptureMetadataOutputObjectsDelegate {
    var onQRScanned: ((String) -> Void)?

    private let captureSession = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupCamera()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }

    private func setupCamera() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return }

        if captureSession.canAddInput(input) {
            captureSession.addInput(input)
        }

        let metadataOutput = AVCaptureMetadataOutput()
        if captureSession.canAddOutput(metadataOutput) {
            captureSession.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
            metadataOutput.metadataObjectTypes = [.qr]
        }

        let preview = AVCaptureVideoPreviewLayer(session: captureSession)
        preview.videoGravity = .resizeAspectFill
        preview.frame = bounds
        layer.addSublayer(preview)
        previewLayer = preview

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.captureSession.startRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let value = object.stringValue else { return }
        onQRScanned?(value)
    }

    deinit {
        captureSession.stopRunning()
    }
}
