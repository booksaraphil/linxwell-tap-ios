import Foundation

/// The gallery's wording: English from the web's `tapOwner.gallery.*`, until `tapMobile.gallery.*`
/// is added to the locale JSON. Codes the app doesn't know get a general message.
enum GalleryText {
    private static func text(_ key: String, _ english: String, count: Int? = nil) -> String {
        let value = t("tapMobile.gallery.\(key)", default: english)
        return count.map { value.replacingOccurrences(of: "{{count}}", with: String($0)) } ?? value
    }

    // MARK: Screen

    static var title: String { text("title", "Gallery") }
    static var subtitle: String { text("subtitle", "Client photos and your own work, in one place.") }
    static var chooseLocation: String { text("chooseLocation", "Choose a location") }
    static var location: String { text("location", "Location") }
    static var photo: String { text("photo", "Gallery photo") }
    static var coveredPhoto: String { text("coveredAlt", "Covered photo") }
    static var reveal: String { text("reveal", "Show photo") }
    static var openHint: String { text("openHint", "Opens the photo") }
    static var details: String { text("details", "Details") }
    static var addedOn: String { text("addedOn", "Added") }
    static var likesTitle: String { text("likesTitle", "Likes") }
    static var credit: String { text("credit", "Credit") }
    static var service: String { text("service", "Service") }
    static var noService: String { text("noService", "No service") }
    static var autoApproved: String { text("autoApproved", "Approved automatically") }
    static var flagged: String { text("flagged", "Possibly unsuitable") }

    static func likes(_ count: Int) -> String { text("likes", "Likes: {{count}}", count: count) }
    static func source(_ photo: GalleryPhoto) -> String {
        photo.isFromClient ? text("fromClient", "From a client") : text("fromYou", "Added by you")
    }
    static func social(_ allowed: Bool) -> String {
        allowed ? text("socialYes", "OK to share on social media") : text("socialNo", "Not agreed for social media")
    }
    static func tab(_ tab: GalleryTab) -> String {
        switch tab {
        case .waiting: text("tab.waiting", "Waiting")
        case .live: text("tab.live", "Live")
        case .hidden: text("tab.hidden", "Hidden")
        }
    }
    static func empty(_ tab: GalleryTab) -> String {
        switch tab {
        case .waiting: text("empty.waiting", "Nothing is waiting for you.")
        case .live: text("empty.live", "No live photos yet. Upload some of your best work to get started.")
        case .hidden: text("empty.hidden", "No hidden photos.")
        }
    }
    static func liveProgress(_ live: Int, of minimum: Int) -> String {
        text("liveProgress", "Live photos: {{count}} of {{total}}", count: live)
            .replacingOccurrences(of: "{{total}}", with: String(minimum))
    }
    static func appearsOnce(_ minimum: Int) -> String {
        text("switch.enabledHint", "It appears once {{count}} photos are live.", count: minimum)
    }
    static func liveHint(_ minimum: Int) -> String {
        text("liveHint", "Your gallery can appear on your Tap page once {{count}} photos are live.", count: minimum)
    }
    static func onlyFirst(_ count: Int) -> String {
        text("onlyFirst", "Showing the first {{count}} photos.", count: count)
    }

    // MARK: Actions

    static func action(_ action: GalleryAction) -> String {
        switch action {
        case .approve: text("action.approve", "Approve")
        case .reject: text("action.reject", "Reject")
        case .hide: text("action.hide", "Hide")
        case .first: text("action.first", "Show first")
        case .delete: t("mobile.common.delete")
        }
    }
    static func done(_ action: GalleryAction) -> String {
        switch action {
        case .approve: text("done.approve", "Photo is live")
        case .reject: text("done.reject", "Photo rejected")
        case .hide: text("done.hide", "Photo hidden")
        case .first: text("done.first", "Photo moved to the front")
        case .delete: text("done.delete", "Photo deleted")
        }
    }
    static func confirmTitle(_ action: GalleryAction) -> String {
        action == .delete
            ? text("deleteConfirmTitle", "Delete this photo for good?")
            : text("unsafeConfirmTitle", "Show this photo to everyone?")
    }
    static func confirmBody(_ action: GalleryAction) -> String {
        action == .delete
            ? text("deleteConfirmBody", "This can't be undone.")
            : text("unsafeConfirmBody", "It was flagged as possibly unsuitable.")
    }

    // MARK: Automatic check

    /// What the check found, or nil when there is nothing to say.
    static func check(_ photo: GalleryPhoto) -> String? {
        guard let check = photo.check else {
            return photo.isWaiting && photo.isFromClient ? text("check.running", "Being checked") : nil
        }
        let reasons = (check.reasons ?? []).map(reason)
        switch check.result {
        case "clear":
            return photo.isWaiting
                ? text("check.clear", "Looks fine. Waiting for your OK.")
                : text("check.clearDone", "Looks fine")
        case "failed":
            let failed = photo.isWaiting
                ? text("check.failed", "Couldn't be checked automatically. Please take a look.")
                : text("check.failedDone", "Couldn't be checked automatically.")
            return ([failed] + reasons.uniqued()).joined(separator: " ")
        default:
            return reasons.isEmpty ? needsALook : reasons.uniqued().joined(separator: " · ")
        }
    }

    private static var needsALook: String { text("reason.other", "Needs a look") }

    static func reason(_ code: String) -> String {
        switch code {
        case "not_finished_work": text("reason.not_finished_work", "May not show finished work")
        case "too_dark_or_blurry": text("reason.too_dark_or_blurry", "Dark or blurry")
        case "more_than_one_person": text("reason.more_than_one_person", "More than one person")
        case "may_be_under_18": text("reason.may_be_under_18", "Someone may be under 18")
        case "private_details": text("reason.private_details", "Private details may be readable")
        case "business_name_or_advert": text("reason.business_name_or_advert", "Shows a business name or advert")
        case "nudity_or_sexual": text("reason.nudity_or_sexual", "Possible nudity or sexual content")
        case "violence_or_injury": text("reason.violence_or_injury", "Possible violence or injury")
        case "hateful_or_offensive": text("reason.hateful_or_offensive", "Possibly offensive")
        case "error": text("reason.error", "The check had a problem.")
        case "refused": text("reason.refused", "The checker wouldn't judge this photo.")
        case "incomplete": text("reason.incomplete", "The check didn't finish.")
        case "unsupported_business": text("reason.unsupported_business", "Your type of business isn't covered by the check yet.")
        default: needsALook
        }
    }

    // MARK: Settings

    static var settings: String { text("settings", "Gallery settings") }
    static func switchTitle(_ key: GallerySwitch) -> String {
        switch key {
        case .enabled: text("switch.enabled", "Show gallery on my Tap page")
        case .clientUploadsEnabled: text("switch.clientUploadsEnabled", "Let clients add photos")
        case .autoApprove: text("switch.autoApprove", "Approve clear photos automatically")
        }
    }
    static func switchHint(_ key: GallerySwitch, minLive: Int?) -> String? {
        switch key {
        case .enabled: minLive.map(appearsOnce)
        case .clientUploadsEnabled: text("switch.clientUploadsEnabledHint", "Clients confirm it's their photo and that you can show it.")
        case .autoApprove: text("switch.autoApproveHint", "Doubtful photos still wait for you. Turn off to approve every photo yourself.")
        }
    }

    // MARK: Upload

    static var upload: String { text("upload.title", "Upload your work") }
    static var choosePhoto: String { text("upload.choose", "Choose a photo") }
    static var takePhoto: String { text("upload.take", "Take a photo") }
    static var chosenPhoto: String { text("upload.previewAlt", "Your chosen photo") }
    static var add: String { text("upload.add", "Add to gallery") }
    static var consent: String {
        text("upload.consent", "The client agreed that we can show this photo in our gallery, on our Linxwell page and website.")
    }
    static var socialConsent: String { text("upload.social", "They also agreed that we can share it on social media.") }
    static var uploadUncertain: String {
        text("upload.uncertain", "The connection dropped, so the photo may or may not have arrived. Check your gallery before adding it again.")
    }
    static func uploaded(live: Bool) -> String {
        live ? text("upload.live", "Photo is live") : text("upload.waiting", "Photo saved. Approve it under Waiting.")
    }
    /// Problems the person can fix with a better photo. Unknown ones are left out.
    static func warning(_ code: String) -> String? {
        switch code {
        case "dark": text("upload.warning.dark", "It looks quite dark.")
        case "blurry": text("upload.warning.blurry", "It looks a little blurry.")
        case "small": text("upload.warning.small", "It's a small photo, so it may not look sharp.")
        default: nil
        }
    }

    // MARK: Errors

    static func error(_ code: String?) -> String {
        switch code {
        case "too_large": text("error.too_large", "That photo is too big. Try a smaller one.")
        case "invalid_photo": text("error.invalid_photo", "We couldn't read that photo. Try a JPEG or PNG.")
        case "invalid_item": text("error.invalid_item", "That service is no longer available. Choose another one.")
        case "too_many": text("error.too_many", "That's a lot of uploads. Please try again in an hour.")
        case "too_many_waiting": text("error.too_many_waiting", "Too many photos are waiting. Review some first.")
        case "tap_not_live": text("error.tap_not_live", "Your Tap account isn't active, so this can't be changed right now.")
        case "not_found": text("error.not_found", "This photo is no longer here.")
        case "not_allowed": text("error.not_allowed", "This photo has changed since you opened the page.")
        case "owner_only": text("error.owner_only", "Only the owner can change this.")
        case "unavailable": text("unavailable", "The gallery is for salons, nail salons and barbershops for now.")
        case "uploads_off": text("error.uploads_off", "Adding photos is switched off.")
        case "consent_required": text("error.consent_required", "Please confirm that the client agreed.")
        case "Unauthorized": text("error.unauthorized", "Please sign in again.")
        default: text("error.other", "Something went wrong. Please try again.") // includes `invalid`
        }
    }

    /// For the list, settings and places, where `not_found` means the gallery, not a photo.
    static func placeError(_ code: String?) -> String {
        code == "not_found" ? text("error.place_not_found", "You no longer have access to this gallery.") : error(code)
    }
}

private extension Array where Element == String {
    func uniqued() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0).inserted }
    }
}
