// swift-tools-version: 6.1
import PackageDescription

// Sequoia backport shim — vendored Tiptoe 1.0.0.
//
// Xcode 26.0–26.3 (the newest Xcode that runs on macOS 15 Sequoia) does not honor SwiftPM package
// *traits* at build time: it neither defines a trait's compilation condition nor links a
// trait-gated dependency. Tiptoe hides its whole GitHub updater behind `#if GitHubSupport`, so
// consumed as a normal remote package under Xcode 26.3 `import TiptoeGitHub` yields an empty module
// ("cannot find type 'TiptoeGitHub'"). Upstream (built on Xcode 26.4) turns the trait on with a
// `traits` key in the Xcode project; that key is a no-op on 26.3.
//
// So this local package rebuilds Tiptoe's two modules from its 1.0.0 sources (copied verbatim under
// Sources/), turning GitHubSupport on the only way Xcode 26.3 respects — a `.define` in the
// TiptoeGitHub target's swiftSettings — and linking AppUpdater unconditionally instead of via the
// `.when(traits:)` condition Xcode 26.3 drops. TiptoeSparkle is not vendored (unused here).
//
// Re-sync on a Tiptoe bump: replace Sources/Tiptoe/ and Sources/TiptoeGitHub/ with the new tag's
// verbatim sources, and match AppUpdater's lower bound to Tiptoe's if it changed. See
// README-MACOS15.md.
let package = Package(
    name: "AdrafinilUpdater",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "Tiptoe", targets: ["Tiptoe"]),
        .library(name: "TiptoeGitHub", targets: ["TiptoeGitHub"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mxcl/AppUpdater", from: "4.1.0"),
    ],
    targets: [
        .target(name: "Tiptoe"),
        .target(
            name: "TiptoeGitHub",
            dependencies: [
                "Tiptoe",
                .product(name: "AppUpdater", package: "AppUpdater"),
            ],
            swiftSettings: [.define("GitHubSupport")],
        ),
    ],
    swiftLanguageModes: [.v6],
)
