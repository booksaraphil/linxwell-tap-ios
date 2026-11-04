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
                onAward: { awardStamp(result) },
                onDismiss: { scanState = .scanning }
            )

        case .awarded(let result):
            AwardSuccessCard(
                result: result,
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
        scanState = .loading

        // Haptic feedback
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        Task {
            do {
                let result: ScanResult = try await api.post(
                    APIRoutes.Scanner.scan,
                    body: ScanRequest(qrData: code)
                )
                scanState = .result(result)
            } catch {
                scanState = .error(error.localizedDescription)
            }
        }
    }

    private func awardStamp(_ result: ScanResult) {
        Task {
            do {
                let _: EmptyResponse = try await api.post(
                    APIRoutes.Scanner.award,
                    body: AwardRequest(publicId: result.publicId)
                )
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                scanState = .awarded(result)
            } catch {
                scanState = .error(error.localizedDescription)
            }
        }
    }
}

// MARK: - Scan state

private enum ScanState {
    case scanning
    case loading
    case result(ScanResult)
    case awarded(ScanResult)
    case error(String)
}

// MARK: - Types

struct ScanResult: Decodable {
    let publicId: String
    let displayName: String
    let programmeName: String
    let visitCount: Int
    let visitsRequired: Int
    let rewardDisplay: String
}

private struct ScanRequest: Encodable {
    let qrData: String
}

private struct AwardRequest: Encodable {
    let publicId: String
}

// MARK: - Result cards

private struct ScanResultCard: View {
    let result: ScanResult
    let onAward: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                Text(result.displayName)
                    .font(.appBody)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                Text(result.programmeName)
                    .font(.appCaption)
                    .foregroundStyle(.secondary)

                // Progress bar
                VStack(spacing: 4) {
                    HStack {
                        Text("\(result.visitCount)/\(result.visitsRequired) stamps")
                            .font(.appSmall)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(result.rewardDisplay)
                            .font(.appSmall)
                            .foregroundStyle(.secondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(uiColor: .systemGray5))
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Theme.brandBlue)
                                .frame(width: geo.size.width * progress)
                        }
                    }
                    .frame(height: 12)
                }

                let remaining = max(result.visitsRequired - result.visitCount, 0)
                if remaining > 0 {
                    Text("\(remaining) more until reward")
                        .font(.appSmall)
                        .foregroundStyle(.secondary)
                }

                // Buttons
                HStack(spacing: 12) {
                    Button("Cancel") { onDismiss() }
                        .font(.appCaption)
                        .fontWeight(.medium)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(uiColor: .systemGray5).opacity(0.3))
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                    Button("Award Stamp") { onAward() }
                        .font(.appCaption)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.brandBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.top, 4)
            }
            .padding(24)
            .background(Color(uiColor: .systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 24)
        }
    }

    private var progress: CGFloat {
        guard result.visitsRequired > 0 else { return 0 }
        return min(CGFloat(result.visitCount) / CGFloat(result.visitsRequired), 1)
    }
}

private struct AwardSuccessCard: View {
    let result: ScanResult
    let onScanAnother: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()

            VStack(spacing: 12) {
                Image(systemName: "party.popper")
                    .font(.system(size: 36))
                    .foregroundStyle(.yellow)
                Text("Stamp Awarded!")
                    .font(.appHeadline)
                    .foregroundStyle(.white)
                Text("\(result.displayName) now has \(result.visitCount) stamps")
                    .font(.appCaption)
                    .foregroundStyle(.secondary)

                let remaining = max(result.visitsRequired - result.visitCount, 0)
                if remaining <= 0 {
                    Text("Reward unlocked: \(result.rewardDisplay)")
                        .font(.appCaption)
                        .fontWeight(.bold)
                        .foregroundStyle(.green)
                        .padding(8)
                        .background(.green.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Button("Scan Another") { onScanAnother() }
                    .font(.appBody)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 12)
                    .background(Color(uiColor: .systemGray5))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.top, 8)
            }
            .padding(24)
            .background(Color(uiColor: .systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 24)
        }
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
