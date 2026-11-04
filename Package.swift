// swift-tools-version: 5.9

// This Package.swift is for reference only.
// In Xcode, add these dependencies via:
//   File → Add Package Dependencies...
//
// Dependencies to add in Xcode:
//
// 1. Clerk iOS SDK
//    URL: https://github.com/clerk/clerk-ios
//    Purpose: Authentication (sign-in, sign-up, session management, MFA)
//
// 2. Supabase Swift
//    URL: https://github.com/supabase/supabase-swift
//    Purpose: Direct DB queries for support tickets + staff permissions (RLS)
//
// 3. Kingfisher
//    URL: https://github.com/onevcat/Kingfisher
//    Purpose: Async image loading and caching (logos, covers, product images)
//
// 4. No KeychainAccess needed — using native Security framework directly
//    (see Core/Keychain/KeychainManager.swift)

import PackageDescription

let package = Package(
    name: "LinxwellTap",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "LinxwellTap", targets: ["LinxwellTap"]),
    ],
    dependencies: [
        .package(url: "https://github.com/clerk/clerk-ios", from: "0.1.0"),
        .package(url: "https://github.com/supabase/supabase-swift", from: "2.0.0"),
        .package(url: "https://github.com/onevcat/Kingfisher", from: "8.0.0"),
    ],
    targets: [
        .target(
            name: "LinxwellTap",
            dependencies: [
                .product(name: "ClerkSDK", package: "clerk-ios"),
                .product(name: "Supabase", package: "supabase-swift"),
                .product(name: "Kingfisher", package: "Kingfisher"),
            ],
            path: "LinxwellTap"
        ),
    ]
)
