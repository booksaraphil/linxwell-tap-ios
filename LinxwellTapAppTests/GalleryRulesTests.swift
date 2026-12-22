import Foundation
import Testing
@testable import LinxwellTapApp

private func photo(_ status: String?, source: String = "client", check: GalleryCheck? = nil, itemId: String? = nil,
                   width: Double? = nil, height: Double? = nil, id: String = "p") -> GalleryPhoto {
    GalleryPhoto(id: id, source: source, status: status, width: width, height: height, itemId: itemId, check: check)
}

@MainActor
struct GalleryRulesTests {
    @Test func appStaysIdleUnderTest() {
        #expect(Configuration.isRunningTests)
    }

    // MARK: Actions

    @Test(arguments: [
        ("pending", [GalleryAction.approve, .reject]),
        ("approved", [.first, .hide, .delete]),
        ("hidden", [.approve, .delete]),
        ("rejected", [.approve, .delete]),
        ("a_status_added_later", []),
    ])
    func allowedActions(status: String, expected: [GalleryAction]) {
        #expect(GalleryAction.allowed(for: photo(status)) == expected)
    }

    @Test func confirmation() {
        let clear = photo("pending", check: GalleryCheck(result: "clear"))
        let unsafe = photo("pending", check: GalleryCheck(result: "unsafe"))
        #expect(!GalleryAction.approve.needsConfirmation(for: clear))
        #expect(GalleryAction.approve.needsConfirmation(for: unsafe))
        #expect(!GalleryAction.reject.needsConfirmation(for: unsafe))
        #expect(GalleryAction.delete.needsConfirmation(for: clear))
    }

    // MARK: Layout and services

    @Test func columnsKeepEveryPhotoAndTheOrder() {
        let photos = (0..<9).map { photo("approved", width: 100, height: $0.isMultiple(of: 2) ? 200 : 100, id: "\($0)") }
        let columns = GalleryRules.columns(photos, count: 2)
        #expect(columns.count == 2)
        #expect(columns.map { $0.first?.id } == ["0", "1"])
        #expect(Set(columns.joined().map(\.id)) == Set(photos.map(\.id)))
        for column in columns { #expect(column.map(\.id) == column.map(\.id).sorted()) }
    }

    @Test func aspectRatio() {
        #expect(photo("approved").aspectRatio == 1)
        #expect(photo("approved", width: 10, height: 0).aspectRatio == 1)
        #expect(photo("approved", width: 200, height: 100).aspectRatio == 2)
        #expect(GalleryRules.gridAspectRatio(photo("approved", width: 900, height: 100)) == 2)
    }

    @Test func removedServiceStillShows() {
        let items = [GalleryItem(id: "a", name: "Gel")]
        #expect(GalleryRules.itemOptions(for: photo("approved", itemId: "a"), items: items) == items)
        #expect(GalleryRules.itemOptions(for: photo("approved"), items: items) == items)
        #expect(GalleryRules.itemOptions(for: photo("approved", itemId: "old"), items: items).map(\.id) == ["old", "a"])
    }

    // MARK: Errors

    @Test func errorKinds() {
        #expect(GalleryRules.errorCode(APIError.httpError(status: 402, path: "/", message: "tap_not_live")) == "tap_not_live")
        #expect(GalleryRules.errorCode(URLError(.timedOut)) == nil)
        #expect(GalleryRules.mayHaveArrived(URLError(.timedOut)))
        #expect(!GalleryRules.mayHaveArrived(URLError(.notConnectedToInternet)))
        #expect(GalleryRules.isCancellation(CancellationError()))
        #expect(GalleryRules.isCancellation(URLError(.cancelled)))
    }
}

@MainActor
struct GalleryTextTests {
    private static let general = GalleryText.error(nil)

    @Test(arguments: [
        "too_large", "invalid_photo", "invalid_item", "too_many", "too_many_waiting", "tap_not_live", "not_found",
        "not_allowed", "owner_only", "unavailable", "uploads_off", "consent_required", "Unauthorized",
    ])
    func knownErrorsHaveTheirOwnWording(code: String) {
        #expect(GalleryText.error(code) != Self.general)
        #expect(!GalleryText.error(code).contains(code))
    }

    @Test(arguments: ["invalid", "a_code_added_later", "Invalid CSRF token"])
    func otherErrorsGetGeneralText(code: String) {
        #expect(GalleryText.error(code) == Self.general)
    }

    @Test func missingGalleryIsNotAMissingPhoto() {
        #expect(GalleryText.placeError("not_found") != GalleryText.error("not_found"))
        #expect(GalleryText.placeError("tap_not_live") == GalleryText.error("tap_not_live"))
    }

    @Test(arguments: [
        "not_finished_work", "too_dark_or_blurry", "more_than_one_person", "may_be_under_18", "private_details",
        "business_name_or_advert", "nudity_or_sexual", "violence_or_injury", "hateful_or_offensive",
        "error", "refused", "incomplete", "unsupported_business",
    ])
    func knownReasonsHaveTheirOwnWording(code: String) {
        #expect(GalleryText.reason(code) != GalleryText.reason("a_reason_added_later"))
        #expect(!GalleryText.reason(code).contains("_"))
    }

    @Test func checkText() {
        #expect(GalleryText.check(photo("pending")) == "Being checked")
        #expect(GalleryText.check(photo("pending", source: "business")) == nil)
        #expect(GalleryText.check(photo("approved")) == nil)
        #expect(GalleryText.check(photo("pending", check: GalleryCheck(result: "clear", reasons: []))) == "Looks fine. Waiting for your OK.")
        #expect(GalleryText.check(photo("approved", check: GalleryCheck(result: "clear"))) == "Looks fine")
        #expect(GalleryText.check(photo("pending", check: GalleryCheck(result: "unsure", reasons: ["may_be_under_18", "too_dark_or_blurry"])))
            == "Someone may be under 18 · Dark or blurry")
        let failed = GalleryText.check(photo("pending", check: GalleryCheck(result: "failed", reasons: ["refused"])))
        #expect(failed?.contains(GalleryText.reason("refused")) == true)
        // Unknown reasons and results still say something, once.
        let unknown = GalleryText.reason("x")
        #expect(GalleryText.check(photo("pending", check: GalleryCheck(result: "unsure", reasons: ["x", "y"]))) == unknown)
        #expect(GalleryText.check(photo("pending", check: GalleryCheck(result: "new_result"))) == unknown)
    }

    @Test func uploadWarnings() {
        for code in ["dark", "blurry", "small"] { #expect(GalleryText.warning(code) != nil) }
        #expect(GalleryText.warning("a_warning_added_later") == nil)
    }

    @Test func numbersAreFilledIn() {
        #expect(GalleryText.liveProgress(3, of: 6) == "Live photos: 3 of 6")
        #expect(GalleryText.liveHint(6).contains("6"))
        #expect(GalleryText.likes(2) == "Likes: 2")
    }
}
