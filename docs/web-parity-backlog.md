# Linxwell Tap — iOS ↔ web backlog

_Created 19 Nov 2026 from a code comparison against the latest web repo (`booksaraphil/Linxwell-Tap`, cloned at `~/Desktop/linxwell tap/web-github`, web app in `apps/web`). Earlier findings: [`web-vs-ios.md`](web-vs-ios.md) (9 Nov)._

**One item per session.** Each item lists what's wrong, where to look and what "done" means. Tick it off here when finished.

Both apps call the same backend, `https://linxwell.app` (`apps/web/src/app/api/**/route.ts`). iOS endpoints are in `LinxwellTap/Core/Networking/APIRoutes.swift` and inline `api.get/post(...)` calls.

---

## In flight

- [ ] **Native shop checkout — merge + verify.** Backend PR: branch `feature/ios-native-shop-checkout` in `Linxwell-Tap` (pushed, PR not merged). iOS: same branch name in this repo (committed `05ed1f4`, **not pushed**). Setup done: `STRIPE_PUBLISHABLE_KEY`, migration `20261119100000_tap_orders_payment_intent_unique.sql`, `payment_intent.succeeded` on the Stripe webhook. Preview deployments are behind Vercel Authentication, so testing is planned on production: merge → one real purchase in the app → refund in Stripe → check the order + devices appear, then get cancelled/deactivated. Also watch the next **web** order (the `checkout.session.completed` handler was refactored into a shared `createHardwareOrder()`).

## Broken in iOS (do first)

1. [ ] **`/api/tenant/features` doesn't exist.** `Core/Session/FeatureManager.swift` calls it and fails closed, so every feature-gated screen is hidden and subscription status is unknown. Web resolves features server-side in `apps/web/src/lib/feature-access.ts` (`computeFeatures`) + `lib/tier-features.ts`. Fix: add the route on the backend (also fixes the React Native app, which calls it too) returning `{ features, tier, subscriptionStatus, addons, isTrialing, hasSubscription }` (see `TenantFeaturesResponse` in iOS).
2. [ ] **Support tickets: create / reply / mark-read fail.** `Features/Profile/SupportViews.swift` POSTs/PATCHes `/api/support/tickets…`, which doesn't exist (reads go straight to Supabase tables `support_tickets`, `support_ticket_messages`). Fix: add the backend routes, or write via Supabase like reads.
3. [ ] **Dead endpoint constants.** `APIRoutes.Onboarding.provision` (`/api/onboarding/provision`) and `APIRoutes.Account.delete` (`/api/account/delete`) don't exist on the backend. Remove them, and confirm account deletion still works (iOS currently sends an email request).
4. [ ] **Automation detail can switch an automation off.** If loading fails, `LoyaltyAutomationDetailView` shows defaults (toggle off); saving overwrites real settings. Show an error with Retry instead. (From `web-vs-ios.md` §2 P3.)
5. [ ] **Silent load failures** look like "empty": `LoyaltyCampaignsView.loadCampaigns`, `DeviceDetailView.load` ("Device not found"), `LoyaltyCustomerDetailView.loadHistory`. Surface errors with Retry. (From `web-vs-ios.md` §3.)

## On the web, missing in iOS

6. [ ] **Devices:** 30-day tap counts on the list, analytics range (7/30/90d) on detail, change experience, disable/re-enable. Web: `apps/web/src/app/(portal)/taps/page.tsx`, `taps/[publicId]/page.tsx`; APIs `/api/analytics`, `/api/assign-experience`, `/api/status`, `/api/devices/:id`. iOS: `Features/Profile/DevicesViews.swift` (rename only).
7. [ ] **Loyalty schemes:** multiple programmes per location, add for locations, delete. Web: `(portal)/loyalty/schemes/page.tsx`; APIs `/api/loyalty/schemes`, `/api/loyalty/delete`.
8. [ ] **Loyalty programme editor:** tiers, images, business address lookup. Web: `(portal)/loyalty/edit/page.tsx`; APIs `/api/loyalty/programme`, `/api/loyalty/programme/tiers`, `/api/branding/upload`.
9. [ ] **Scanner devices:** list + remove paired scanners (iOS can only pair). Web: `(portal)/loyalty/scanner-devices/page.tsx`; API `/api/scanner/devices`.
10. [ ] **Services — copy menu to another location.** API `/api/services/copy-to-location`.
11. [ ] **Services — menu preview + QR download page.** Web: `(portal)/services/[menuId]/preview/page.tsx`, `services/qr/page.tsx`.
12. [ ] **Services — import from a website URL.** API `/api/import-from-url`.
13. [ ] **Shop — bespoke order request form** (iOS only has a mailto link). API `/api/shop/bespoke`.
14. [ ] **Multiple businesses:** rename/edit a business and switch between businesses. Web: `(portal)/my-business/page.tsx`; APIs `/api/businesses/:id`, `/api/locations?business_id=`.
15. [ ] **Save language to the server.** API `/api/user/locale`.
16. [ ] **Smaller gaps** (from `web-github/MOBILE-VS-WEB-AUDIT.md`): location timezone, feedback on/off toggle, WPA3 option for Wi-Fi.

## Both platforms (from `web-vs-ios.md` §4)

17. [ ] **Password reset** ("Forgot password?") — missing on iOS, 404 on web. Clerk supports email-code reset.
18. [ ] **Confirm before sending a campaign**, with the recipient count; block sending when the count is unknown.
19. [ ] **Feedback pagination** — both load only 50.

## Housekeeping

- [ ] **Apple Pay** for the shop (optional): Merchant ID in Apple Developer, Apple Pay certificate in Stripe, Apple Pay capability in Xcode, `ApplePayMerchantID` in `LinxwellTapApp-Info.plist`.
- [ ] **Web repo type-check is broken on `main`:** `apps/web/src/types/database.types.ts` and `src/types/supabase.ts` contain raw JSON (`{"types":"…"}`) instead of TypeScript; tests import `vitest`, which isn't installed. 103 pre-existing errors; builds pass only because `next.config.js` sets `ignoreBuildErrors: true`.
- [ ] **Translation keys:** web uses `tapOwner.*`, iOS `tapMobile.*`; new shop/checkout strings in iOS use `t(key, default:)` and aren't in `Localizable.strings` yet.
- [ ] **`.gitignore`** for this repo (`.DS_Store`, `xcuserdata/`).
