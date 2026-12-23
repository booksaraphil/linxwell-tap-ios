import SwiftUI
import PhotosUI

/// Icon and accent colour of a landing-page button. Colours match the live page.
struct LandingButtonLook {
    let symbol: String
    let color: Color

    init(_ action: PageConfigAction) {
        let (symbol, hex): (String, UInt) = switch action.actionType {
        case "review": ("star.fill", 0x4285F4)
        case "book": ("calendar", 0x3B82F6)
        case "instagram": ("camera.fill", 0xE4405F)
        case "facebook": ("person.2.fill", 0x1877F2)
        case "tiktok": ("music.note", 0x010101)
        case "youtube": ("play.rectangle.fill", 0xFF0000)
        case "wifi": ("wifi", 0x0EA5E9)
        case "website": ("globe", 0x22C55E)
        case "services": ("menucard.fill", 0xA855F7)
        case "loyalty": ("heart.fill", 0xEC4899)
        case "pay_by_bank": ("banknote.fill", 0x14B8A6)
        case "feedback": ("archivebox.fill", 0x6366F1)
        case "entertainment": ("square.grid.3x3.fill", 0xF59E0B)
        default: (action.metadata?["iconName"]?.stringValue.flatMap { linkIcons[$0] } ?? "link", 0x64748B)
        }
        self.symbol = symbol
        color = Color(hex: hex)
    }
}

/// Editable landing-page mock: tap the cover or logo to change the photo, the name or
/// tagline to edit the text.
struct LandingPreview: View {
    @Binding var logoUrl: String?
    @Binding var coverUrl: String?
    let brandColor: String?
    let name: String
    let tagline: String
    let style: LandingFontStyle
    let tint: String
    let buttons: [PageConfigAction]
    let socialLinks: [PageConfigAction]
    let onEditTitle: () -> Void
    let onEditTagline: () -> Void

    private enum Photo: String { case logo, cover }

    @Environment(APIClient.self) private var api
    @State private var picking: Photo = .cover
    @State private var isPickerPresented = false
    @State private var isMenuPresented = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var uploading: Photo?
    @State private var errorMessage: String?

    private static let logoSize: CGFloat = 108
    private let outline = Color(uiColor: .systemGray3)
    private let dash = StrokeStyle(lineWidth: 2, dash: [8, 6])

    private var background: Color { Color(hexString: brandColor) ?? Color(hexString: LandingPage.defaultBackgroundHex)! }
    private var isDarkPage: Bool { LandingPage.isDark(hex: brandColor) }
    private var textColor: Color { isDarkPage ? .white : Color(hex: 0x1A2B38) }
    private var hasDarkButtons: Bool { tint == "dark" || (tint != "light" && isDarkPage) }

    var body: some View {
        VStack(spacing: 0) {
            cover
            header
            VStack(spacing: 14) {
                ForEach(buttons, id: \.actionType, content: button)
            }
            .padding(.horizontal, 16)
            .padding(.top, 28)
            if !socialLinks.isEmpty { socials }
            Text(verbatim: "Powered by Linxwell")
                .font(.footnote)
                .foregroundStyle(textColor.opacity(0.7))
                .padding(.vertical, 24)
        }
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 40))
        .overlay(RoundedRectangle(cornerRadius: 40).strokeBorder(outline, lineWidth: 2).allowsHitTesting(false))
        .confirmationDialog(photoTitle(picking), isPresented: $isMenuPresented, titleVisibility: .visible) {
            Button(t("tapMobile.design.changePhoto", default: "Change photo")) { isPickerPresented = true }
            Button(t("tapMobile.design.removePhoto", default: "Remove photo"), role: .destructive) { setURL(nil, for: picking) }
            Button(t("mobile.common.cancel"), role: .cancel) {}
        }
        .photosPicker(isPresented: $isPickerPresented, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            pickedItem = nil
            Task { await upload(item, for: picking) }
        }
        .errorAlert($errorMessage, title: t("tapMobile.design.uploadFailedTitle", default: "Upload failed"))
    }

    // MARK: Cover, logo, name

    private var cover: some View {
        Button { edit(.cover) } label: {
            Color(uiColor: .systemGray6)
                .frame(height: 216)
                .overlay {
                    if let coverUrl {
                        RemoteImage(url: coverUrl)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "camera.fill").font(.system(size: 28))
                            Text(t("tapMobile.design.addCover", default: "Tap to add cover photo"))
                        }
                        .foregroundStyle(.secondary)
                        // Clear of the logo, which overlaps the bottom edge.
                        .padding(.bottom, 24)
                    }
                }
                .overlay { if coverUrl == nil { Rectangle().strokeBorder(outline, style: dash) } }
                .overlay { uploadOverlay(.cover) }
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(uploading != nil)
        .accessibilityLabel(coverUrl == nil ? t("tapMobile.design.addCover", default: "Tap to add cover photo") : photoTitle(.cover))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            logo.padding(.top, -Self.logoSize / 2)
            VStack(alignment: .leading, spacing: 6) {
                Button(action: onEditTitle) {
                    HStack(alignment: .top, spacing: 4) {
                        style.heading(name, size: 22)
                            .foregroundStyle(textColor)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "pencil.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(textColor.opacity(0.5))
                    }
                }
                .accessibilityLabel(name)
                .accessibilityHint(t("tapMobile.design.editTitleHint", default: "Edit title"))
                Button(action: onEditTagline) {
                    if let tagline = tagline.nilIfBlank {
                        style.tagline(tagline, size: 16).foregroundStyle(textColor.opacity(0.8))
                    } else {
                        Text(t("tapMobile.design.addTagline", default: "Add a tagline"))
                            .italic()
                            .foregroundStyle(textColor.opacity(0.4))
                    }
                }
                .multilineTextAlignment(.leading)
                .accessibilityHint(t("tapMobile.design.editTaglineHint", default: "Edit tagline"))
            }
            .padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private var logo: some View {
        Button { edit(.logo) } label: {
            Group {
                if let logoUrl {
                    // Whole logo on white, as on the live page.
                    RemoteImage(url: logoUrl, contentMode: .fit)
                        .padding(10)
                        .frame(width: Self.logoSize, height: Self.logoSize)
                        .background(.white)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "camera.fill")
                        Text(t("tapMobile.design.addLogo", default: "Add logo")).font(.footnote)
                    }
                    .foregroundStyle(.secondary)
                    .frame(width: Self.logoSize, height: Self.logoSize)
                    .background(Color(uiColor: .systemGray6))
                }
            }
            .overlay { uploadOverlay(.logo) }
            .clipShape(Circle())
            .overlay {
                if logoUrl == nil {
                    Circle().strokeBorder(outline, style: dash)
                } else {
                    Circle().strokeBorder(background, lineWidth: 3)
                }
            }
            .contentShape(Circle())
        }
        .disabled(uploading != nil)
        .accessibilityLabel(logoUrl == nil ? t("tapMobile.design.addLogo", default: "Add logo") : photoTitle(.logo))
    }

    // MARK: Buttons

    private func button(_ action: PageConfigAction) -> some View {
        let look = LandingButtonLook(action)
        return HStack(spacing: 14) {
            Image(systemName: look.symbol)
                .font(.system(size: 20))
                .foregroundStyle(look.color)
                .frame(width: 48, height: 48)
                .background(look.color.opacity(0.18), in: Circle())
            Text(action.label)
                .font(.body.weight(.medium))
                .foregroundStyle(hasDarkButtons ? .white : Color(hex: 0x1A2B38))
            Spacer(minLength: 8)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(hasDarkButtons ? .white.opacity(0.6) : .black.opacity(0.35))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(hasDarkButtons ? Color(hex: 0x262626) : .white, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        .accessibilityElement(children: .combine)
    }

    private var socials: some View {
        HStack(spacing: 16) {
            ForEach(socialLinks, id: \.actionType) { link in
                let look = LandingButtonLook(link)
                Image(systemName: look.symbol)
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(look.color, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel(link.label)
            }
        }
        .padding(.top, 24)
    }

    // MARK: Photos

    @ViewBuilder
    private func uploadOverlay(_ photo: Photo) -> some View {
        if uploading == photo {
            Color.black.opacity(0.4).overlay(ProgressView().tint(.white))
        }
    }

    private func photoTitle(_ photo: Photo) -> String {
        switch photo {
        case .cover: t("tapMobile.design.coverPhoto", default: "Cover photo")
        case .logo: t("tapMobile.design.logo", default: "Logo")
        }
    }

    private func edit(_ photo: Photo) {
        picking = photo
        if (photo == .cover ? coverUrl : logoUrl) == nil { isPickerPresented = true } else { isMenuPresented = true }
    }

    private func setURL(_ url: String?, for photo: Photo) {
        if photo == .cover { coverUrl = url } else { logoUrl = url }
    }

    private func upload(_ item: PhotosPickerItem, for photo: Photo) async {
        uploading = photo
        defer { uploading = nil }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  let jpeg = UIImage(data: raw)?.jpegData(compressionQuality: 0.8) else {
                errorMessage = t("tapMobile.design.unreadablePhoto", default: "That photo couldn't be read. Please try another.")
                return
            }
            setURL(try await api.uploadBrandingImage(jpeg, type: photo.rawValue), for: photo)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
