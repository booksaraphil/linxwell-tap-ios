# Linxwell Tap — iOS (Swift)

Native iOS app built with SwiftUI, targeting iOS 17+.

## Setup

1. Open the project in Xcode 15+
2. Add package dependencies (File → Add Package Dependencies):
   - `https://github.com/clerk/clerk-ios` (authentication)
   - `https://github.com/supabase/supabase-swift` (support tickets, staff permissions)
   - `https://github.com/onevcat/Kingfisher` (image loading)
3. Add your keys to the Xcode scheme environment or Info.plist:
   - `ClerkPublishableKey` — your Clerk publishable key
   - `SupabaseURL` — your Supabase project URL
   - `SupabaseAnonKey` — your Supabase anon key
4. Add Satoshi font files (.otf) to `Resources/` and register in Info.plist under `UIAppFonts`
5. Build and run on iOS 17+ simulator or device

## Project structure

```
LinxwellTap/
├── App/                    # App entry point, root view
├── Core/
│   ├── Auth/               # Clerk sign-in/sign-up
│   ├── Guest/              # Guest workspace management
│   ├── Keychain/           # Secure token storage
│   ├── Networking/         # API client, routes, configuration
│   └── Session/            # Observable session store
├── Features/
│   ├── Feedback/           # Feedback list, detail, insights
│   ├── Loyalty/            # Loyalty dashboard, customers, campaigns, etc.
│   ├── Onboarding/         # Welcome → get started → setup flow
│   ├── Profile/            # Profile, settings, devices, team, etc.
│   ├── Scanner/            # QR code scanner (AVFoundation)
│   ├── DevicePair/         # Kiosk pairing
│   ├── Services/           # Service menus
│   └── Shop/               # Products, orders
├── Navigation/             # Tab shell + per-tab NavigationStacks
├── Shared/
│   ├── Components/         # Reusable UI components
│   ├── Extensions/         # Swift extensions
│   ├── Theme/              # Colors, fonts, design tokens
│   └── Types/              # Shared type definitions
└── Resources/              # Fonts, assets
```

## Architecture

- **SwiftUI** with `@Observable` (iOS 17 Observation framework)
- **async/await** for all networking
- **Native Keychain** for secure token storage (no third-party wrapper)
- **Clerk iOS SDK** for authentication
- **NavigationStack** with typed routes per tab
- API client mirrors the React Native `apiClient()` pattern exactly
