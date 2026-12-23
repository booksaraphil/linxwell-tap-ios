import SwiftUI
import PhotosUI
import UIKit
import AVFoundation

// MARK: - Models (services/import.tsx)

private struct ProposedService: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var category: String?
    var priceFrom: Double?
    var priceTo: Double?
    var durationMinutes: Int?
    var description: String?
    var confidence: String?
    var flags: [String]?
    var selected = true

    enum CodingKeys: String, CodingKey {
        case name, category, priceFrom, priceTo, durationMinutes, description, confidence, flags
    }
}

private struct UploadResult: Decodable { let url: String; let contentType: String }
private struct ExtractBody: Encodable { let url: String; let contentType: String }
private struct ExtractResult: Decodable { let services: [ProposedService]?; let error: String? }
/// Confirm payload carries only the editable service fields (RN drops confidence/flags).
private struct ConfirmBody: Encodable {
    struct Item: Encodable {
        let name: String
        let category: String?
        let priceFrom: Double?
        let priceTo: Double?
        let durationMinutes: Int?
        let description: String?
    }
    let services: [Item]
    let skipDuplicates = true
}
private struct ConfirmResult: Decodable { let imported: Int; let duplicates: [String]? }

private func priceText(_ from: Double?, _ to: Double?) -> String {
    switch (from, to) {
    case let (f?, t?) where f != t: "\(Formatting.price(f)) – \(Formatting.price(t))"
    case let (f?, _): Formatting.price(f)
    case let (nil, t?): Formatting.price(t)
    default: "-"
    }
}

private func durationText(_ minutes: Int?) -> String {
    guard let minutes else { return "" }
    if minutes < 60 { return "\(minutes)min" }
    let h = minutes / 60, m = minutes % 60
    return m > 0 ? "\(h)h \(m)min" : "\(h)h"
}

// MARK: - Screen

struct ServiceImportView: View {
    var targetMenuId: String?

    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum Step { case upload, extracting, review, done }

    @State private var step: Step = .upload
    @State private var services: [ProposedService] = []
    @State private var result: ConfirmResult?
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showCameraDenied = false
    @State private var isImporting = false
    @State private var error: String?

    private var selectedCount: Int { services.filter(\.selected).count }
    private var hasUnsavedEdits: Bool { step == .extracting || step == .review }

    var body: some View {
        Group {
            switch step {
            case .upload: uploadStep
            case .extracting: extractingStep
            case .review: reviewStep
            case .done: doneStep
            }
        }
        .navigationTitle(t("tapMobile.servicesImport.headerTitle"))
        .tracksUnsavedEdits(hasUnsavedEdits)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                defer { photoItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self) { await process(data) }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture { image in
                showCamera = false
                if let data = image?.jpegData(compressionQuality: 0.8) { Task { await process(data) } }
            }
            .ignoresSafeArea()
        }
        .alert(t("tapMobile.servicesImport.cameraPermTitle"), isPresented: $showCameraDenied) {
            Button(t("mobile.common.close"), role: .cancel) {}
        } message: { Text(t("tapMobile.servicesImport.cameraPermBody")) }
    }

    // Step 1
    private var uploadStep: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "sparkles.rectangle.stack").font(.system(size: 44)).foregroundStyle(.purple).padding(.top, 32)
                Text(t("tapMobile.servicesImport.uploadTitle")).font(.title2.bold()).multilineTextAlignment(.center)
                Text(t("tapMobile.servicesImport.uploadBody")).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let error { InlineErrorBanner(message: error) }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { openCamera() } label: { Label(t("tapMobile.servicesImport.takePhoto"), systemImage: "camera") }
                        .buttonStyle(PrimaryButtonStyle())
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(t("tapMobile.servicesImport.chooseLibrary"), systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.brandBlue))
                }
            }
            .padding(24)
        }
    }

    // Step 2
    private var extractingStep: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text(t("tapMobile.servicesImport.extractingTitle")).font(.headline)
            Text(t("tapMobile.servicesImport.extractingBody")).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // Step 3
    private var reviewStep: some View {
        let grouped = Dictionary(grouping: services.indices) { services[$0].category?.nilIfBlank ?? "Uncategorised" }
        return List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("tapMobile.servicesImport.reviewTitle")).font(.title3.bold())
                    Text(t("tapMobile.servicesImport.reviewSubtitle", ["count": services.count, "selected": selectedCount]))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
                if let error { InlineErrorBanner(message: error).listRowBackground(Color.clear) }
            }
            ForEach(grouped.keys.sorted(), id: \.self) { category in
                Section(category) {
                    ForEach(grouped[category] ?? [], id: \.self) { index in
                        ProposedRow(service: $services[index])
                            .swipeActions {
                                Button(role: .destructive) { services.remove(at: index) } label: {
                                    Label(t("tapMobile.servicesImport.serviceCardRemove"), systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { Task { await confirm() } } label: {
                if isImporting { ProgressView().tint(.white) }
                else { Text(t("tapMobile.servicesImport.importButton", ["count": selectedCount])) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(selectedCount == 0 || isImporting)
            .padding(16)
            .background(.bar)
        }
    }

    // Step 4
    private var doneStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(.green)
            Text(t("tapMobile.servicesImport.doneTitle")).font(.title2.bold())
            Text(t("tapMobile.servicesImport.doneSubtitle", ["count": result?.imported ?? 0])).foregroundStyle(.secondary)
            if let duplicates = result?.duplicates, !duplicates.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("tapMobile.servicesImport.doneDuplicatesSkipped")).font(.subheadline.bold())
                    Text(duplicates.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 10))
            }
            Button(t("tapMobile.servicesImport.importMore")) { reset() }.buttonStyle(PrimaryButtonStyle())
            Button(t("tapMobile.servicesImport.backToServices")) { dismiss() }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Actions

    private func openCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: showCameraDenied = true
        default: showCamera = true
        }
    }

    private func process(_ imageData: Data) async {
        error = nil
        step = .extracting
        do {
            // Upload goes through APIClient so it carries auth headers (RN's raw fetch didn't).
            let jpeg = UIImage(data: imageData)?.jpegData(compressionQuality: 0.8) ?? imageData
            let upload: UploadResult = try await api.upload(
                "/api/services/import/upload", fileData: jpeg, fileName: "menu.jpg", mimeType: "image/jpeg"
            )
            let extracted: ExtractResult = try await api.post(
                "/api/services/import/extract", body: ExtractBody(url: upload.url, contentType: upload.contentType)
            )
            if let message = extracted.error {
                error = message
                step = .upload
                return
            }
            services = extracted.services ?? []
            step = .review
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? t("tapMobile.servicesImport.defaultError")
            step = .upload
        }
    }

    private func confirm() async {
        let selected = services.filter(\.selected)
        guard !selected.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            let body = ConfirmBody(services: selected.map {
                .init(name: $0.name, category: $0.category, priceFrom: $0.priceFrom, priceTo: $0.priceTo,
                      durationMinutes: $0.durationMinutes, description: $0.description)
            })
            result = try await api.post("/api/services/import/confirm",
                                        body: LocationScoped(locationId: try await api.currentLocationId(), body: body))
            step = .done
            // Without the new menu, the next save would remove it.
            await store.load(api: api, session: session, force: true)
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? "Failed to import services."
        }
    }

    private func reset() {
        step = .upload
        error = nil
        services = []
        result = nil
    }
}

private struct ProposedRow: View {
    @Binding var service: ProposedService
    @State private var editing = false

    private var confidence: (String, StatusVariant)? {
        switch service.confidence {
        case "high": (t("tapMobile.servicesImport.confidenceHigh"), .success)
        case "medium": (t("tapMobile.servicesImport.confidenceMedium"), .warning)
        case "low": (t("tapMobile.servicesImport.confidenceLow"), .error)
        default: nil
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { service.selected.toggle() } label: {
                Image(systemName: service.selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(service.selected ? Theme.brandBlue : .secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(service.name)
            .accessibilityAddTraits(service.selected ? .isSelected : [])

            VStack(alignment: .leading, spacing: 4) {
                if editing {
                    TextField(t("tapMobile.menuEditor.itemModalNamePlaceholder"), text: $service.name)
                        .textFieldStyle(.roundedBorder)
                } else {
                    Text(service.name).font(.subheadline.weight(.medium))
                }
                HStack(spacing: 8) {
                    Text(priceText(service.priceFrom, service.priceTo)).monospacedDigit()
                    if let duration = service.durationMinutes { Text(durationText(duration)) }
                    if let confidence { StatusPill(label: confidence.0, variant: confidence.1) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let description = service.description?.nilIfBlank {
                    Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            Button(editing ? t("tapMobile.servicesImport.serviceCardDone") : t("tapMobile.servicesImport.serviceCardEdit")) {
                editing.toggle()
            }
            .font(.caption.weight(.medium))
            .buttonStyle(.borderless)
        }
        .opacity(service.selected ? 1 : 0.55)
    }
}

/// UIImagePickerController camera wrapper (SwiftUI has no camera picker).
private struct CameraCapture: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}
