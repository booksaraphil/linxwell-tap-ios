import SwiftUI
import PhotosUI

// MARK: - Style options (FontStylePicker.tsx / ButtonTintPicker.tsx)

private let fontOptions: [(value: String, label: String, preview: String)] = [
    ("default", "Default", "Clean & Modern"),
    ("classic", "Classic", "ELEGANT SERIF"),
    ("editorial", "Editorial", "Bold Statement"),
    ("modern", "Modern", "SANS GEOMETRIC"),
]

private let tintOptions: [(value: String, label: String, description: String)] = [
    ("auto", "Auto", "Adapts to your brand colour"),
    ("light", "Light", "Light translucent buttons"),
    ("dark", "Dark", "Dark solid buttons"),
]

/// Approximates each landing-page font style with system fonts.
private func headingFont(_ style: String) -> Font {
    switch style {
    case "classic": .system(.title2, design: .serif)
    case "editorial": .system(.title, design: .default).weight(.black)
    case "modern": .system(.title3, design: .rounded).weight(.semibold)
    default: .title2.weight(.bold)
    }
}

/// Customer-facing preview link (RN `/tap/preview?owner=<experience id>`).
@MainActor
private func landingPreviewURL(_ store: PageConfigStore) -> URL? {
    guard let id = store.experience?.id else { return nil }
    return URL(string: "\(Configuration.tapWebURL)/tap/preview?owner=\(id.queryEncoded)")
}

// MARK: - Design ((profile-stack)/design.tsx)

struct DesignEditorView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL

    private struct Draft: Equatable {
        var brandColor = Color.white
        var tagline = ""
        var title = ""
        var logoUrl: String?
        var coverUrl: String?
        var backgroundStyle = "default"
        var buttonTint = "auto"
    }

    @State private var draft = Draft()
    @State private var baseline: Draft?
    @State private var editingField: TextField?
    @State private var fieldText = ""
    @State private var isSaving = false
    @State private var notice: String?
    @State private var errorMessage: String?

    private enum TextField: String, Identifiable { case title, tagline; var id: String { rawValue } }

    private var isDirty: Bool { baseline != nil && draft != baseline }

    var body: some View {
        Group {
            if store.experience != nil {
                editor
            } else if store.response == nil {
                ProgressView().controlSize(.large)
            } else {
                ContentUnavailableView(t("tapMobile.design.noExperienceBody"), systemImage: "paintpalette")
            }
        }
        .navigationTitle(t("tapMobile.design.headerTitle"))
        .toolbar {
            if isDirty {
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if isSaving { ProgressView() } else { Text(t("mobile.common.save")) }
                    }
                    .disabled(isSaving)
                    .accessibilityLabel(t("tapMobile.design.saveAccessibility"))
                }
            }
        }
        .onChange(of: store.experience?.id, initial: true) { _, _ in syncFromStore() }
        .alert(editingField == .title ? "Title" : "Tagline",
               isPresented: Binding(get: { editingField != nil }, set: { if !$0 { editingField = nil } })) {
            SwiftUI.TextField(editingField == .title ? "Welcome" : "Tell customers what you do", text: $fieldText)
            Button(t("mobile.common.cancel"), role: .cancel) {}
            Button(t("mobile.common.done")) {
                if editingField == .title { draft.title = fieldText } else { draft.tagline = fieldText }
            }
        }
        .alert(t("tapMobile.design.savedTitle"), isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .errorAlert($errorMessage)
    }

    private var editor: some View {
        Form {
            Section {
                ColorPicker(selection: $draft.brandColor, supportsOpacity: false) {
                    rowLabel("paintpalette", Theme.brandBlue, "tapMobile.design.brandColourLabel", "tapMobile.design.brandColourDesc")
                }
                Picker(selection: $draft.backgroundStyle) {
                    ForEach(fontOptions, id: \.value) { Text("\($0.label) · \($0.preview)").tag($0.value) }
                } label: {
                    rowLabel("textformat", .purple, "tapMobile.design.styleLabel", "tapMobile.design.styleDesc")
                }
                Picker(selection: $draft.buttonTint) {
                    ForEach(tintOptions, id: \.value) { Text($0.label).tag($0.value) }
                } label: {
                    rowLabel("circle.lefthalf.filled", .teal, "tapMobile.design.buttonTintLabel", "tapMobile.design.buttonTintDesc")
                }
                // RN shows "coming soon" here; the actions editor already supports reordering.
                Button { router.profilePath.append(.experiences) } label: {
                    rowLabel("arrow.up.arrow.down", .orange, "tapMobile.design.reorderLabel", "tapMobile.design.reorderDesc")
                }
            }

            Section {
                LandingPreview(
                    draft: $draft.logoUrl, cover: $draft.coverUrl,
                    brandColor: draft.brandColor, name: store.experience?.name ?? "",
                    title: draft.title, tagline: draft.tagline,
                    style: draft.backgroundStyle, tint: draft.buttonTint,
                    actions: store.actions.filter(\.isEnabled).sorted { $0.sortOrder < $1.sortOrder },
                    onEditTitle: { fieldText = draft.title; editingField = .title },
                    onEditTagline: { fieldText = draft.tagline; editingField = .tagline }
                )
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            if let url = landingPreviewURL(store) {
                Section {
                    Button { openURL(url) } label: {
                        Label(t("tapMobile.design.tryLandingPageButton"), systemImage: "arrow.up.forward.square")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel(t("tapMobile.design.tryLandingPageAccessibility"))
                }
            }
        }
    }

    private func rowLabel(_ icon: String, _ color: Color, _ title: String, _ desc: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(t(title)).foregroundStyle(.primary)
                Text(t(desc)).font(.caption).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: icon).foregroundStyle(color) }
    }

    private func syncFromStore() {
        guard let experience = store.experience else { return }
        let loaded = Draft(
            brandColor: Color(hexString: experience.brandColor) ?? .white,
            tagline: experience.tagline ?? "", title: experience.title ?? "",
            logoUrl: experience.logoUrl?.nilIfBlank, coverUrl: experience.coverUrl?.nilIfBlank,
            backgroundStyle: experience.backgroundStyle?.nilIfBlank ?? "default",
            buttonTint: experience.buttonTint?.nilIfBlank ?? "auto"
        )
        draft = loaded
        baseline = loaded
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.saveBranding(BrandingSave(
                brandColor: draft.brandColor.hexString, tagline: draft.tagline.nilIfBlank, title: draft.title.nilIfBlank,
                logoUrl: draft.logoUrl, coverUrl: draft.coverUrl,
                backgroundStyle: draft.backgroundStyle, buttonTint: draft.buttonTint
            ), api: api, session: session)
            syncFromStore()
            notice = t("tapMobile.design.savedBody")
        } catch {
            errorMessage = t("tapMobile.design.errorBody")
        }
    }
}

/// Interactive landing-page mock — ports `PhonePreview` (tap logo/cover to upload,
/// tap title/tagline to edit).
private struct LandingPreview: View {
    @Binding var draft: String?   // logo URL
    @Binding var cover: String?
    let brandColor: Color
    let name: String
    let title: String
    let tagline: String
    let style: String
    let tint: String
    let actions: [PageConfigAction]
    let onEditTitle: () -> Void
    let onEditTagline: () -> Void

    @Environment(APIClient.self) private var api
    @State private var logoItem: PhotosPickerItem?
    @State private var coverItem: PhotosPickerItem?
    @State private var uploading: String?
    @State private var errorMessage: String?

    private var textColor: Color { brandColor.prefersLightForeground ? .white : .black }

    private var buttonBackground: Color {
        switch tint {
        case "light": .white.opacity(0.75)
        case "dark": .black.opacity(0.85)
        default: brandColor.prefersLightForeground ? .white.opacity(0.2) : .black.opacity(0.55)
        }
    }

    private var buttonText: Color { tint == "light" ? .black : .white }

    var body: some View {
        VStack(spacing: 0) {
            PhotosPicker(selection: $coverItem, matching: .images) {
                ZStack {
                    if let cover { RemoteImage(url: cover) } else {
                        textColor.opacity(0.08).overlay(Label("Add cover", systemImage: "photo.badge.plus").foregroundStyle(textColor.opacity(0.7)))
                    }
                    if uploading == "cover" { ProgressView() }
                }
                .frame(height: 140)
                .clipped()
            }
            .contextMenu { if cover != nil { Button(t("mobile.common.delete"), role: .destructive) { cover = nil } } }
            .accessibilityLabel("Cover image")

            VStack(spacing: 10) {
                PhotosPicker(selection: $logoItem, matching: .images) {
                    ZStack {
                        if let logo = draft { RemoteImage(url: logo) } else {
                            Color(uiColor: .secondarySystemBackground).overlay(Image(systemName: "photo.badge.plus").foregroundStyle(.secondary))
                        }
                        if uploading == "logo" { ProgressView() }
                    }
                    .frame(width: 72, height: 72)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                }
                .contextMenu { if draft != nil { Button(t("mobile.common.delete"), role: .destructive) { draft = nil } } }
                .accessibilityLabel("Logo")
                .padding(.top, -36)

                Button(action: onEditTitle) {
                    Text(title.nilIfBlank ?? name)
                        .font(headingFont(style))
                        .textCase(style == "classic" || style == "modern" ? .uppercase : nil)
                        .tracking(style == "classic" ? 2 : 0)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(textColor)
                }
                .accessibilityHint("Edit title")
                Button(action: onEditTagline) {
                    Text(tagline.nilIfBlank ?? "Add a tagline")
                        .font(.subheadline)
                        .foregroundStyle(textColor.opacity(tagline.isEmpty ? 0.5 : 0.85))
                        .multilineTextAlignment(.center)
                }
                .accessibilityHint("Edit tagline")

                VStack(spacing: 8) {
                    ForEach(actions.prefix(6)) { action in
                        Text(action.label)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(buttonText)
                            .background(buttonBackground, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.top, 6)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(brandColor)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color(uiColor: .separator)))
        .onChange(of: logoItem) { _, item in Task { await upload(item, type: "logo") } }
        .onChange(of: coverItem) { _, item in Task { await upload(item, type: "cover") } }
        .errorAlert($errorMessage, title: "Upload failed")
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
            if type == "logo" { draft = url } else { cover = url }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Preview modal (app/preview.tsx)

struct PagePreviewView: View {
    @Environment(PageConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                if store.response == nil {
                    ProgressView().controlSize(.large)
                } else if let url = landingPreviewURL(store) {
                    ContentUnavailableView {
                        Label(t("tapMobile.preview.title", default: "See what customers see"), systemImage: "eye")
                    } description: {
                        Text(t("tapMobile.preview.body", default: "Open your landing page exactly as customers see it when they tap or scan."))
                    } actions: {
                        Button(t("tapMobile.preview.openButton", default: "Open preview")) { openURL(url) }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ContentUnavailableView {
                        Label(t("tapMobile.preview.noExperienceTitle", default: "Nothing to preview yet"), systemImage: "eye")
                    } description: {
                        Text(t("tapMobile.preview.noExperienceBody", default: "Set up your landing page first, then come back to preview it."))
                    }
                }
            }
            .navigationTitle(t("tapMobile.preview.headerTitle", default: "Preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.close")) { dismiss() } } }
        }
    }
}
