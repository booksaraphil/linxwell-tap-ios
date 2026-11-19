# Linxwell Tap — Web portal vs iOS app

_Compared 9 Nov 2026. Web = `~/Desktop/web` (`linxwell.app` business portal); iOS = this project (`LinxwellTap/`). Both talk to the same `linxwell.app` API and Clerk account. Web findings come from `~/Desktop/web/docs/ux-review.md`; iOS was checked in code, not yet in a full run-through._

## 1. Features

| Area | Web portal | iOS app | Notes |
|---|---|---|---|
| Feedback inbox, detail, AI insights | ✅ | ✅ | Same data and statuses |
| Landing-page design (colour, style, tint, logo, cover) | ✅ | ✅ | |
| Google reviews + social links | ✅ | ✅ | |
| Review inbox (customer ratings list) | — | ✅ | iOS-only screen |
| Custom links | ✅ | ✅ | |
| Actions editor (reorder / toggle all landing buttons) | — (Design "reorder" is "coming soon") | ✅ | iOS-only |
| Wi-Fi | ✅ | ✅ | |
| Services / menus: list, editor, AI import | ✅ | ✅ | |
| Menu preview page, QR-code download page | ✅ | — | Web-only |
| Publish a menu to other locations | ✅ | — | Web-only |
| Loyalty: dashboard, customers, customer settings, insights, rewards, stamp card, campaigns, automations | ✅ | ✅ | |
| Loyalty schemes (one programme across several locations) | ✅ | — | Web-only |
| Stamp a card by scanning the customer's QR | Kiosk page only | ✅ (camera scanner) | iOS stamps directly; web needs a paired kiosk |
| Scanner/kiosk device pairing | ✅ (Account) | ✅ (Device pair) | |
| NFC Tap devices list + detail | ✅ (with per-device tap analytics) | ✅ (no analytics) | Web shows tap counts per device |
| Locations (switch, add, edit, delete) + new business | ✅ (My business) | ✅ | |
| Team (invite, roles, locations) | ✅ | ✅ | |
| Support tickets | — (email / WhatsApp links only) | ✅ | iOS-only |
| Shop + orders | ✅ | ✅ | |
| Billing (Stripe) | ✅ | ✅ (opens browser) | |
| Delete account | ✅ | ✅ (email request) | |
| Sign in with Google | ✅ | ✅ | |
| Sign in with Apple | — | ✅ | iOS needs it for App Review |
| Push notifications | — | ✅ (needs APNs entitlement) | |

**Gaps worth closing:** iOS lacks per-device tap analytics, menu QR download/preview, multi-location menu publishing and loyalty schemes. The web lacks the review inbox, the actions editor and support tickets.

## 2. Do the web review's findings also apply to iOS?

| Web finding | iOS | Detail |
|---|---|---|
| **A1** No password reset ("Forgot password?" → 404) | ❌ **Also a gap** | iOS has no "Forgot password" at all — same lock-out. |
| **P11** "Send now" emails a whole segment with no confirmation; count failure shows "0" but sends | ❌ **Same issue** | iOS sends on one tap; if the count fails to load it shows 0 and the button stays enabled. |
| **P8** Feedback inbox capped at 50, search only covers loaded items | ❌ **Same cap** | iOS loads 50 with no paging. (Load *errors* are shown properly in iOS.) |
| **P3** Automations: failed load looks like "all off" | ⚠️ **Worse on one screen** | The list shows errors properly, but **Automation detail** silently shows defaults with the toggle *off* if loading fails — saving then overwrites the real settings and switches the automation off. |
| **P12** Loyalty failure looks like "not set up" / zeros | ✅ Fixed | Dashboard, stamp card and insights show an error with Retry. |
| **P7** Publish-to-all marks failed locations as published | — N/A | iOS has no multi-location publishing. |
| **P2** "All automations" switch saves nothing | — N/A | No such switch in iOS. |
| **P1, H3** WhatsApp links wrong / placeholder | — N/A | iOS uses email links. |
| **P10** "Revoke device" with no confirmation | — N/A | iOS can't revoke devices. |
| **A2** No autofill hints | ✅ Fine | iOS sets email/password/one-time-code content types. |
| **P4** Low-contrast grey text | ✅ Mostly fine | iOS uses system `.secondary` colours, which meet contrast. |
| **P9** Inaccessible pop-ups | ✅ Fine | iOS sheets/alerts are native and VoiceOver-aware. |
| **P5** Native `alert()`/`confirm()` | ✅ Fine | iOS uses native confirmation dialogs (appropriate on iOS). |
| **Wi-Fi mixed save model** | ✅ Fine | iOS saves everything with one Save button. |
| Guest onboarding stored only in browser storage | ✅ Fine | iOS keeps the guest token and flag in the Keychain. |
| Removed reward tiers can come back | ❌ **Same** | Ported "best effort" delete from React Native. |
| Hard-coded English on translated screens | ⚠️ **Some** | iOS: Support screen, "Continue with Apple", guest prompts, "Delete account and all locations"/"Start over?", latitude/longitude labels. |
| **C1–C4** Customer pages (404, titles, errors, payment page) | Affects iOS businesses too | Customers always land on the web pages, whichever app the business uses. |

## 3. Other iOS-only issues found while comparing

| Issue | Effect | Where |
|---|---|---|
| Campaign history fails silently to "No history" | Owners can't tell failure from no campaigns | `LoyaltyCampaignsView.loadCampaigns` |
| Device detail shows "Device not found" when loading fails | Looks like the device was removed | `DeviceDetailView.load` |
| Customer stamp history fails silently to "No history" | Looks like no visits | `LoyaltyCustomerDetailView.loadHistory` |
| `/api/tenant/features` returns 404 (backend) | iOS treats the business as unsubscribed (Shop checkout blocked, billing label wrong) | Backend route missing; web calls it too |

## 4. Suggested fixes, both platforms

1. **Password reset** on web and iOS (Clerk supports reset by email code on both).
2. **Confirm before sending a campaign**, with recipient count; block sending when the count is unknown (both).
3. **iOS Automation detail:** show an error instead of defaults when loading fails (iOS, small fix).
4. **Feedback pagination** (both).
5. **Silent load failures:** surface errors with Retry (web: many pages; iOS: the four in section 3).
6. **Feature gaps:** decide whether per-device analytics, menu QR/preview and loyalty schemes should come to iOS, and the review inbox / support tickets to the web.
