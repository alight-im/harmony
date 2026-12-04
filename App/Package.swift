// swift-tools-version: 6.4
import PackageDescription
import Foundation

/// Harmony's release version, the same in every Harmony package. CI
/// releases it when it names the current release week (RELEASES.md).
let version: String = "26.10.4"

/// Swift 6.4 language settings every target uses: approachable concurrency,
/// explicit `any`, and imports that must name what they use.
let languageSettings: [SwiftSetting] = [
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
]

/// Language settings plus the experimental `anyAppleOS` availability that
/// SwiftNIO QUIC's API (and so `HarmonyClient`'s transport) is gated on.
let quicSettings: [SwiftSetting] = languageSettings + [
  .enableExperimentalFeature("AnyAppleOSAvailability")
]

/// Fails the build on `try?` and on an empty `catch` (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "HarmonyErrorHandling", package: "ErrorHandling")]

// Only the native tunnel host uses the SDK. Standalone Harmony checkouts
// without the SDK have no ACS capability.
let sdkPath = "../../../swift-packages/acs-external"
let hasSDK = FileManager.default.fileExists(
  atPath: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent(sdkPath).appendingPathComponent("Package.swift").path)
let sdkDependency: [Target.Dependency] = hasSDK ? [
  .product(name: "ACSSDK", package: "acs-external", condition: .when(platforms: [.macOS, .linux])),
  .product(name: "AlightAccountSessions", package: "alight-account", condition: .when(platforms: [.macOS, .linux])),
  .product(name: "AlightAccountOutsiderFramework", package: "alight-account", condition: .when(platforms: [.macOS, .linux])),
] : []

let package = Package(
  name: "HarmonyApp",
  platforms: [.iOS("27.0"), .macOS("27.0")],
  products: [
    // xtool bundles the iOS app from the package's one library product, whose
    // target holds the `@main` app. `harmony-server build mac` builds the
    // executable product that SwiftPM makes for the `Harmony` target.
    .library(name: "HarmonyiOS", targets: ["HarmonyAppMain"]),
    // The tunnel's launch agent, bundled in the Mac app.
    .executable(name: "harmony-tunnel", targets: ["HarmonyTunnel"]),
  ],
  dependencies: [
    .package(path: "../Core"),
    .package(path: "../Plugins/Wire"),
    .package(path: "../Plugins/HSR"),
    .package(path: "../../../swift-packages/kwift-db"),
    .package(path: "../../../swift-packages/kten"),
    .package(path: "../../../swift-packages/model-board"),
    .package(path: "../../../swift-packages/alight-ui"),
    .package(path: "../../../swift-packages/alight-account"),
    .package(path: "../../../infrastructure/cairn-external"),
    .package(url: "https://github.com/gonzalezreal/swift-markdown-ui", from: "2.4.1"),
    .package(url: "https://github.com/apple/swift-log.git", from: "1.12.1"),
    .package(path: "../Tools/ErrorHandling"),
  ] + (hasSDK ? [.package(path: sdkPath)] : []),
  targets: [
    // The views and app logic.
    .target(
      name: "HarmonyApp",
      dependencies: [
        .product(name: "HarmonyClient", package: "Core"),
        .product(name: "HarmonyCore", package: "Core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
        .product(name: "MarkdownUI", package: "swift-markdown-ui"),
        .product(name: "HarmonyPluginWire", package: "Wire"),
        .product(name: "HSRAppPackage", package: "HSR"),
        .product(name: "Kten", package: "kten"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "AlightUIOutsiderUI", package: "alight-ui"),
        .product(name: "AlightUIInternalUI", package: "alight-ui"),
        // Model and effort names (ReasoningEffortName).
        .product(name: "ModelBoard", package: "model-board"),
        // The device's Alight Account, shared by every Alight app.
        .product(name: "AlightAccount", package: "alight-account"),
        .product(name: "AlightAccountUI", package: "alight-account"),
        .product(name: "CairnAPIExternalFramework", package: "cairn-external"),
        .target(name: "HarmonyTunnelAgent", condition: .when(platforms: [.macOS])),
      ],
      resources: [.process("Resources")],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    // The iOS app's `@main`, which xtool wraps in the app bundle.
    .target(
      name: "HarmonyAppMain",
      dependencies: ["HarmonyApp"],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    // The Mac app's `@main`, which `harmony-server build mac` bundles.
    .executableTarget(
      name: "Harmony",
      dependencies: ["HarmonyApp"],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    // Runs Work's tools on this computer for the tunnel (docs/DATA.md, Tunnel).
    .target(
      name: "HarmonyTunnelAgent",
      dependencies: [
        .product(name: "HarmonyClient", package: "Core"),
        .product(name: "HarmonyCore", package: "Core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "HarmonyHSR", package: "HSR"),
      ] + sdkDependency,
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "HarmonyTunnel",
      dependencies: [
        "HarmonyTunnelAgent",
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "Logging", package: "swift-log"),
      ],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyAppTests",
      dependencies: [
        "HarmonyApp",
        .product(name: "AlightAccount", package: "alight-account"),
        .target(name: "HarmonyTunnelAgent", condition: .when(platforms: [.macOS])),
        .product(name: "HarmonyClient", package: "Core"),
        .product(name: "HarmonyCore", package: "Core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "Logging", package: "swift-log"),
        // ThemeMode, which DeviceSettings exposes and the settings tests use.
        .product(name: "AlightUIOutsiderUI", package: "alight-ui"),
        .product(name: "HarmonyHSR", package: "HSR", condition: .when(platforms: [.macOS])),
      ] + sdkDependency,
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
  ],
  swiftLanguageModes: [.v6]
)
