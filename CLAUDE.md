# Linxwell Tap iOS app: context for Claude Code

Read this first. Written 22 Dec 2026 from the code, the docs in `docs/` and the Tap web repo.

## What this is

The **business** app for Linxwell Tap (NFC/QR stands and plaques for any business: feedback, loyalty,
service menus, shop). Native SwiftUI, iOS 17+. Customers never need it: everything they see is a web page
on `linxwell-tap.app`, opened from a tap.

| What | Where |
|---|---|
| This app (Xcode project `LinxwellTapApp.xcodeproj`) | `~/Desktop/linxwell tap/ios`, GitHub `booksaraphil/linxwell-tap-ios` |
| The server it calls (`https://linxwell.app`) | Tap web repo, GitHub `booksaraphil/Linxwell-Tap`, cloned at `~/Desktop/linxwell tap/web-github` (Next.js in `apps/web`, API routes in `apps/web/src/app/api/**/route.ts`) |
| Feature plans | `web-github/docs/` (e.g. `GALLERY-PHASE-1-PLAN.md` on branch `feat/gallery`) |
| iOS gaps against the web, one item per session | `docs/web-parity-backlog.md` (and `docs/web-vs-ios.md`) |
| Linxwell salon platform (separate product, same database) | `~/Developer/linxwell` (linxwell.co.uk). Has its own SwiftUI app, `apps/ios/Linxwell`. Don't change it from here |

**Not the app:** `web-github/apps/ios` is an older scaffold (placeholder sign-in, no Xcode project). Plans in the
web repo sometimes say `apps/ios` and describe that copy: check against this repo's code before "fixing" anything.
`~/Desktop/linxwell tap/web`, `…/mobile`, `…/ios 1` and `~/Desktop/ios` are stale copies.

## Rules

- **Live data.** The app's `Info.plist` has the production Clerk key, Supabase project and `https://linxwell.app`.
  Paying businesses use the same database. Test with a test business; never create, change or delete real
  businesses' data to try something.
- **Server code lives in the web repo.** If the app needs a route or a change, write it down (or work on a branch
  of `web-github` when asked); don't work around a server problem on the phone. Schema changes are migration files
  applied only after the owner agrees.
- **Git:** work on a branch from `main`; commit or push only when asked. End commit messages with the Co-Authored-By
  line your session gives you. `git stash list` holds the owner's backup from 13 Dec: leave it.
- **Only add** to what the server returns and accepts; installed app versions must keep working.

## Build and run

- Open `LinxwellTapApp.xcodeproj` (schemes `LinxwellTapApp` and `LinxwellTapClip`). Builds clean in Xcode (22 Dec 2026).
- Command line: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project LinxwellTapApp.xcodeproj
  -scheme LinxwellTapApp -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build`
- **New files need no project edits:** the project uses synchronised folders (Xcode 16 format), so a `.swift` file
  added under `LinxwellTap/` is built automatically. Adding a *target* (e.g. unit tests) is done in Xcode.
- **Tests:** target `LinxwellTapAppTests` (Swift Testing, folder of the same name; new files are picked up). Run with
  Cmd-U, or the command above with `test` instead of `build`. Only the gallery is covered so far. The app stays idle
  under test (`Configuration.isRunningTests`), and tests use fakes or a stub, never the live server. No mock server:
  use SwiftUI previews with sample data for screens.
- Other server: set `API_BASE_URL` in the scheme's environment (Debug only), e.g. `http://localhost:3000` with
  `npm run dev` in `web-github/apps/web`.
- One simulator at a time (this Mac has 8 GB).

## How the app works

- **Entry:** `App/LinxwellTapApp.swift` → `RootView` (sign-in, onboarding or tabs) → `Navigation/TabShell.swift`:
  five tabs (Feedback, Services, Loyalty, Shop, Account), each a `NavigationStack` with typed routes in
  `Navigation/*NavigationStack.swift` and `AppRouter`. The tab bar is full: new areas open from an existing tab.
- **Sign-in:** Clerk iOS SDK (`Core/Auth`). Guests get a workspace token (`Core/Guest`, header `x-guest-token`).
- **Session:** `Core/Session/SessionStore.swift` (`tenantId` = the current *location*; `generation` changes on
  switch), `FeatureManager`, `PermissionsManager`. `PageConfigStore` holds the Tap page's buttons.
- **Networking:** `Core/Networking/APIClient.swift`, injected with `@Environment(APIClient.self)`.
  - Sends `Authorization: Bearer <Clerk token>`; on mutations also `x-client-type: mobile` and a CSRF token
    (header + cookie, fetched from `/api/csrf-token`, one retry on "Invalid CSRF token").
  - Paths are joined as strings, so `?query` works. Encode query values (`queryEncoded`).
  - Request bodies are sent as declared (camelCase, no key conversion).
  - Responses are decoded with `.convertFromSnakeCase`: declare camelCase properties. Use `getRaw` for free-form JSON.
  - `upload(…)` sends one multipart file plus string fields, with a 60 s timeout; other calls time out at 15 s.
  - `/api/loyalty/*` gets `locationId` added automatically (`scopedToLocation`).
  - Errors: `APIError.httpError(status:path:message:)`, message from the body's `error` / `message`.
  - Route constants in `APIRoutes.swift` (some calls are still inline).
- **Images:** Kingfisher (`KFImage`). **Payments:** Stripe iOS (shop checkout).
- **Text:** `t("key")` / `t("key", default: "English")` (`Shared/Localization/L10n.swift`). `.lproj` files are
  generated by `scripts/generate_localizations.py` from the Expo app's locale JSON (`tapMobile.*`, `tapAuth.*` …);
  don't edit them by hand. New strings: `t(key, default:)` with English until they're added to the source JSON.
- **Look:** `Shared/Theme` (brand blue `Theme.brandBlue`), `Shared/Components`. Standard iOS controls first.

## Current state (22 Dec 2026)

- `main` = everything so far: screens for all five tabs, native shop checkout, the Wi-Fi App Clip, support tickets
  through `APIRoutes.Support`. Last code change 26 Nov 2026; the web has moved a lot since (see the backlog).
- **Photo Gallery, salon side: built on branch `feat/gallery`, not shipped** (plan
  `web-github/docs/GALLERY-PHASE-1-PLAN.md`, "iOS app"). See the next section.
- `.gitignore` is missing (`.DS_Store` and `xcuserdata/` show as changes).

## Photo Gallery (`Features/Gallery`)

- **Opens from** a row in the Services tab, shown only when `GET /api/gallery/places` returns a place (never from the
  app's own permissions). Waiting is a list (swipe to approve or reject); Live and Hidden are a grid (long-press menu).
- **Files:** `GalleryRules` (allowed actions, upload fields), `GalleryText` (all wording, error codes and check reasons),
  `GalleryPhotoPrep` (2000 px JPEG under 4 MB), `GalleryStore` (state, one per app), `GalleryBackend` (server calls;
  previews use `SampleGalleryBackend`, so they never reach a server), `GalleryViews`, `GalleryUploadView`.
- Unknown codes get general text. Photo links last an hour, so they are never stored; images are cached in memory only.
- Text keys are `tapMobile.gallery.*`, English only until they are added to the locale JSON.
- **Waits for the server:** the web repo's `feat/gallery` must be merged and `20261222100000_tap_gallery.sql` applied.
  Until then `/places` fails and the row stays hidden. Then test end to end with a test business.
- **Waits for the owner:** approval on the web only at launch? (plan, decision 4); Apple's rules for apps that show
  people's photos, before App Store review.
- **To raise for the web plan:**
  - `check: null` means "being checked", but also "the check never ran" if the job after the upload died. Such a photo
    says "Being checked" for ever. Retry it, or mark it `failed` after a few minutes.
  - An upload whose answer is lost can be added twice. Accept an optional id from the app and ignore repeats.
  - Lists stop at 200 photos, with no way to get the rest. Add paging.
  - A waiting count per place in `/places` would allow a badge on the Gallery row.
  - The plan's "Fix in the app's `APIClient` first" describes the old `apps/ios` scaffold; this app needs none of it.
