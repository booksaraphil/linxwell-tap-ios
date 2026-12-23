import SwiftUI
import UIKit

// MARK: - Font styles

/// Heading fonts of the landing page, as the web page draws them.
enum LandingFontStyle: String, CaseIterable, Identifiable {
    case standard = "default", classic, editorial, modern

    var id: String { rawValue }

    /// Older pages can hold other values ("gradient", "solid"); they use the default fonts.
    init(value: String) { self = Self(rawValue: value) ?? .standard }

    var label: String {
        switch self {
        case .standard: t("tapMobile.design.styleDefault", default: "Default")
        case .classic: t("tapMobile.design.styleClassic", default: "Classic")
        case .editorial: t("tapMobile.design.styleEditorial", default: "Editorial")
        case .modern: t("tapMobile.design.styleModern", default: "Modern")
        }
    }

    func heading(_ text: String, size: CGFloat) -> Text {
        switch self {
        case .standard: Text(text).font(.system(size: size, weight: .bold))
        case .classic: Text(text.uppercased()).font(.custom("Georgia-Bold", size: size)).tracking(size * 0.08)
        case .editorial: Text(text).font(.custom("Georgia-Bold", size: size))
        case .modern: Text(text.uppercased()).font(.system(size: size, weight: .heavy)).tracking(size * 0.12)
        }
    }

    func tagline(_ text: String, size: CGFloat) -> Text {
        switch self {
        case .standard: Text(text).font(.system(size: size))
        case .classic: Text(text).font(.custom("Georgia", size: size)).tracking(size * 0.03)
        case .editorial: Text(text).font(.custom("Georgia-Italic", size: size))
        case .modern: Text(text).font(.system(size: size)).tracking(size * 0.04)
        }
    }
}

// MARK: - Customise landing page ((profile-stack)/design.tsx)

struct DesignEditorView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store
    @Environment(PageLiveStore.self) private var pageLive
    @Environment(\.openURL) private var openURL

    private struct Draft: Equatable {
        /// nil until the owner picks a colour.
        var brandColor: String?
        var tagline = ""
        var title = ""
        var logoUrl: String?
        var coverUrl: String?
        var backgroundStyle = "default"
        var buttonTint = "auto"
        /// Action types, top to bottom.
        var buttonOrder: [String] = []
    }

    private enum EditorSheet: String, Identifiable {
        case brandColour, style, reorder
        var id: String { rawValue }
    }

    private enum TextField: String, Identifiable { case title, tagline; var id: String { rawValue } }

    @State private var draft = Draft()
    @State private var baseline: Draft?
    @State private var sheet: EditorSheet?
    @State private var editingField: TextField?
    @State private var fieldText = ""
    @State private var isSaving = false
    @State private var isOpening = false
    @State private var notice: String?
    @State private var errorMessage: String?

    private var isDirty: Bool { baseline != nil && draft != baseline }

    private var buttons: [PageConfigAction] {
        LandingPage.sort(LandingPage.buttons(store.actions, primaryActionId: store.primaryActionId), by: draft.buttonOrder)
    }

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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.backgroundPrimary)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await save() } } label: {
                    if isSaving { ProgressView() } else { Text(t("mobile.common.save")).fontWeight(.semibold) }
                }
                .disabled(!isDirty || isSaving)
                .accessibilityLabel(t("tapMobile.design.saveAccessibility"))
            }
        }
        .onChange(of: store.experience?.id, initial: true) { _, _ in syncFromStore() }
        .tracksUnsavedEdits(isDirty)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .brandColour:
                BrandColourPicker(hex: $draft.brandColor)
                    .ignoresSafeArea()
                    .presentationDetents([.medium, .large])
            case .style:
                StyleSheet(selection: $draft.backgroundStyle)
                    .presentationDetents([.medium, .large])
            case .reorder:
                ReorderSheet(buttons: buttons) { draft.buttonOrder = $0 }
            }
        }
        .alert(t(editingField == .title ? "tapMobile.design.textSheetTitleLabel" : "tapMobile.design.textSheetTaglineLabel"),
               isPresented: Binding(get: { editingField != nil }, set: { if !$0 { editingField = nil } })) {
            SwiftUI.TextField(t(editingField == .title ? "tapMobile.design.titlePlaceholder" : "tapMobile.design.taglinePlaceholder"),
                              text: $fieldText)
            Button(t("mobile.common.cancel"), role: .cancel) {}
            Button(t("mobile.common.done")) {
                if editingField == .title {
                    draft.title = fieldText.trimmed
                } else {
                    draft.tagline = String(fieldText.trimmed.prefix(LandingPage.maxTaglineLength))
                }
            }
        }
        .alert(t("tapMobile.design.savedTitle"), isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .errorAlert($errorMessage)
    }

    private var editor: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(t("tapMobile.design.pageTitle", default: "Your landing page"))
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(t("tapMobile.design.pageIntro",
                           default: "This is what customers see when they tap your QR code. Add a cover photo, logo, and tagline to make it yours."))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)

                VStack(spacing: 16) {
                    row(t("tapMobile.design.brandColourLabel"), t("tapMobile.design.brandColourDesc"), opens: .brandColour) {
                        Image(systemName: "paintbrush.fill")
                            .foregroundStyle(brandIconColor)
                            .frame(width: 40, height: 40)
                            .background(Color(hexString: draft.brandColor) ?? .clear, in: Circle())
                    }
                    row(t("tapMobile.design.styleLabel"), LandingFontStyle(value: draft.backgroundStyle).label, opens: .style) {
                        Text(verbatim: "Aa").fontWeight(.semibold)
                    }
                    tintCard
                    row(t("tapMobile.design.reorderLabel"), t("tapMobile.design.reorderDesc"), opens: .reorder) {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                }
                .padding(.horizontal, 16)

                LandingPreview(
                    logoUrl: $draft.logoUrl, coverUrl: $draft.coverUrl,
                    brandColor: draft.brandColor, name: draft.title.nilIfBlank ?? store.experience?.name ?? "",
                    tagline: draft.tagline, style: LandingFontStyle(value: draft.backgroundStyle), tint: draft.buttonTint,
                    buttons: buttons, socialLinks: LandingPage.socialLinks(store.actions),
                    onEditTitle: { fieldText = draft.title; editingField = .title },
                    onEditTagline: { fieldText = draft.tagline; editingField = .tagline }
                )
                .padding(.horizontal, 4)
                .padding(.top, 8)

                if let url = LandingPage.previewURL(experienceId: store.experience?.id, isGuest: session.isGuest) {
                    Button { Task { await openPage(orElse: url) } } label: {
                        Label(t("tapMobile.design.tryLandingPageButton"), systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .background(Theme.brandBlue, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isOpening)
                    .padding(.vertical, 8)
                    .accessibilityLabel(t("tapMobile.design.tryLandingPageAccessibility"))
                    if isDirty {
                        Text(t("tapMobile.design.unsavedHint", default: "Save first to see your latest changes there."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }

    /// Readable on the chosen colour.
    private var brandIconColor: Color {
        guard Color(hexString: draft.brandColor) != nil else { return .secondary }
        return LandingPage.isDark(hex: draft.brandColor) ? .white : Color(hex: 0x1A2B38)
    }

    /// The live page, or a new preview link: the older link needs the owner signed in on the web.
    private func openPage(orElse url: URL) async {
        isOpening = true
        defer { isOpening = false }
        openURL((try? await pageLive.refresh())?.viewURL() ?? url)
    }

    private func row(_ title: String, _ subtitle: String, opens target: EditorSheet,
                     @ViewBuilder icon: () -> some View) -> some View {
        Button { sheet = target } label: {
            HStack(spacing: 14) {
                icon()
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 40)
                    .overlay(Circle().strokeBorder(Color(uiColor: .systemGray4)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.textPrimary)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private var tintCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t("tapMobile.design.buttonTintLabel")).font(.body.weight(.medium))
            Picker(t("tapMobile.design.buttonTintLabel"), selection: $draft.buttonTint) {
                Text(t("tapMobile.design.tintAuto", default: "Auto")).tag("auto")
                Text(t("tapMobile.design.tintLight", default: "Light")).tag("light")
                Text(t("tapMobile.design.tintDark", default: "Dark")).tag("dark")
            }
            .pickerStyle(.segmented)
            Text(t("tapMobile.design.tintAutoHint", default: "Auto matches your background colour"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .card()
    }

    private func syncFromStore() {
        guard let experience = store.experience else { return }
        let loaded = Draft(
            brandColor: experience.brandColor?.nilIfBlank,
            tagline: experience.tagline ?? "", title: experience.title ?? "",
            logoUrl: experience.logoUrl?.nilIfBlank, coverUrl: experience.coverUrl?.nilIfBlank,
            backgroundStyle: experience.backgroundStyle?.nilIfBlank ?? "default",
            buttonTint: experience.buttonTint?.nilIfBlank ?? "auto",
            buttonOrder: LandingPage.buttons(store.actions, primaryActionId: store.primaryActionId).map(\.actionType)
        )
        draft = loaded
        baseline = loaded
    }

    private func save() async {
        // An untouched title is the location's name: leave it unset, so renaming still changes the page.
        let title = draft.title.nilIfBlank
        var branding = BrandingSave(
            brandColor: draft.brandColor, tagline: draft.tagline.nilIfBlank,
            title: title == store.experience?.name ? nil : title,
            logoUrl: draft.logoUrl, coverUrl: draft.coverUrl,
            // Older styles ("dark", "gradient") would hide the brand colour on the live page.
            backgroundStyle: LandingFontStyle(value: draft.backgroundStyle).rawValue, buttonTint: draft.buttonTint
        )
        if draft.buttonOrder != baseline?.buttonOrder {
            let buttons = buttons
            branding.actions = LandingPage.applying(buttons, to: store.actions).map { PageConfigActionUpdate($0) }
            // The page puts its primary action first whatever the order, so move that too.
            if store.primaryActionId != nil { branding.primaryActionId = buttons.first?.id }
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.saveBranding(branding, api: api, session: session)
            syncFromStore()
            notice = t("tapMobile.design.savedBody")
        } catch {
            errorMessage = PageSaveError.message(for: error, otherwise: "tapMobile.design.errorBody")
        }
    }
}

private extension View {
    func card() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
    }
}

// MARK: - Sheets

/// The system colour picker (grid, spectrum, sliders and hex).
private struct BrandColourPicker: UIViewControllerRepresentable {
    @Binding var hex: String?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.title = t("tapMobile.design.brandColourLabel")
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(Color(hexString: hex) ?? .white)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var parent: BrandColourPicker
        init(parent: BrandColourPicker) { self.parent = parent }

        func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            parent.hex = Color(uiColor: color).hexString
        }

        func colorPickerViewControllerDidFinish(_ picker: UIColorPickerViewController) { parent.dismiss() }
    }
}

private struct StyleSheet: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(LandingFontStyle.allCases) { style in
                let isSelected = style == LandingFontStyle(value: selection)
                Button { selection = style.rawValue } label: {
                    HStack {
                        style.heading(style.label, size: 21).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if isSelected { Image(systemName: "checkmark").foregroundStyle(Theme.brandBlue) }
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(style.label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            .navigationTitle(t("tapMobile.design.styleLabel"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.done")) { dismiss() } } }
        }
    }
}

private struct ReorderSheet: View {
    @State var buttons: [PageConfigAction]
    let onChange: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(buttons, id: \.actionType) { action in
                    let look = LandingButtonLook(action)
                    Label {
                        Text(action.label)
                    } icon: {
                        Image(systemName: look.symbol).foregroundStyle(look.color)
                    }
                    .padding(.vertical, 6)
                }
                .onMove { from, to in
                    buttons.move(fromOffsets: from, toOffset: to)
                    onChange(buttons.map(\.actionType))
                }
            }
            .environment(\.editMode, .constant(.active))
            .overlay {
                if buttons.isEmpty {
                    ContentUnavailableView(t("tapMobile.design.noButtons", default: "No buttons on your page yet"),
                                           systemImage: "rectangle.stack")
                }
            }
            .navigationTitle(t("tapMobile.design.reorderLabel"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.done")) { dismiss() } } }
        }
    }
}

// MARK: - Preview modal (app/preview.tsx)

struct PagePreviewView: View {
    @Environment(PageConfigStore.self) private var store
    @Environment(PageLiveStore.self) private var pageLive
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var liveURL: URL?
    @State private var hasChecked = false
    @State private var loadError: String?

    /// Without the go-live feature on the website, its older preview link still works.
    private var url: URL? {
        liveURL ?? LandingPage.previewURL(experienceId: store.experience?.id, isGuest: session.isGuest)
    }

    /// Asked for each time: preview links stop working after 24 hours.
    private func check() async {
        loadError = nil
        do {
            liveURL = try await pageLive.refresh()?.viewURL()
            hasChecked = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let loadError {
                    ErrorStateView(message: loadError) { await check() }
                } else if store.response == nil || !hasChecked {
                    ProgressView().controlSize(.large)
                } else if let url {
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
            .task { await check() }
            .navigationTitle(t("tapMobile.preview.headerTitle", default: "Preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.close")) { dismiss() } } }
        }
    }
}
