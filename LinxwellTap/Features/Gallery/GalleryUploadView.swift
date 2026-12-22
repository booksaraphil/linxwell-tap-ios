import AVFoundation
import PhotosUI
import SwiftUI

/// Add the business's own work. The client's consent is required before it can be sent.
struct GalleryUploadView: View {
    @Environment(GalleryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var picked: PhotosPickerItem?
    @State private var jpeg: Data?
    @State private var preview: UIImage?
    @State private var isPreparing = false
    @State private var showCamera = false
    @State private var showCameraDenied = false
    @State private var itemId: String?
    @State private var consent = false
    @State private var social = false
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                photoSection
                if let items = store.page?.items, !items.isEmpty {
                    Section {
                        Picker(GalleryText.service, selection: $itemId) {
                            Text(GalleryText.noService).tag(String?.none)
                            ForEach(items) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                }
                Section {
                    GalleryCheckbox(text: GalleryText.consent, isOn: $consent)
                    GalleryCheckbox(text: GalleryText.socialConsent, isOn: $social)
                }
                if let error { InlineErrorBanner(message: error).listRowBackground(Color.clear) }
            }
            .disabled(isSending)
            .navigationTitle(GalleryText.upload)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("mobile.common.cancel")) { dismiss() }.disabled(isSending)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { Task { await send() } } label: {
                    if isSending { ProgressView().tint(.white) } else { Text(GalleryText.add) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canSend)
                .opacity(canSend || isSending ? 1 : 0.5)
                .padding(16)
                .background(.bar)
            }
        }
        .interactiveDismissDisabled(isSending)
        // Restarts, dropping the earlier photo, when another one is picked meanwhile.
        .task(id: picked) {
            guard let picked else { return }
            await use { await Self.load(picked) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture { image in
                showCamera = false
                guard let image else { return }
                picked = nil
                Task { await use { await GalleryPhotoPrep.prepare(image) } }
            }
            .ignoresSafeArea()
        }
        .alert(t("tapMobile.servicesImport.cameraPermTitle"), isPresented: $showCameraDenied) {
            Button(t("mobile.common.close"), role: .cancel) {}
        } message: { Text(t("tapMobile.servicesImport.cameraPermBody")) }
    }

    private var photoSection: some View {
        Section {
            if isPreparing {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            } else if let preview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 320)
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel(GalleryText.chosenPhoto)
            }
            PhotosPicker(selection: $picked, matching: .images) {
                Label(GalleryText.choosePhoto, systemImage: "photo.on.rectangle")
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(action: openCamera) { Label(GalleryText.takePhoto, systemImage: "camera") }
            }
        }
        .disabled(isPreparing)
    }

    private var canSend: Bool { jpeg != nil && consent && !isSending && !isPreparing }

    private func openCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: showCameraDenied = true
        default: showCamera = true
        }
    }

    private static func load(_ item: PhotosPickerItem) async -> Data? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return await GalleryPhotoPrep.prepare(data)
    }

    /// Shrinks the photo at once, so the preview is exactly what will be sent.
    private func use(_ prepare: () async -> Data?) async {
        error = nil
        jpeg = nil
        preview = nil
        isPreparing = true
        let prepared = await prepare()
        guard !Task.isCancelled else { return }
        isPreparing = false
        jpeg = prepared
        preview = prepared.flatMap(UIImage.init(data:))
        if prepared == nil { error = GalleryText.error("invalid_photo") }
    }

    private func send() async {
        guard canSend, let jpeg else { return }
        isSending = true
        error = nil
        error = await store.upload(jpeg, consent: consent, social: social, itemId: itemId)
        isSending = false
        if error == nil { dismiss() }
    }
}

private struct GalleryCheckbox: View {
    let text: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(isOn ? Theme.brandBlue : .secondary)
                Text(text).font(.subheadline).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "1" : "0")
        .accessibilityAction { isOn.toggle() }
    }
}
