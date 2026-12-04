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

/// Fails the build on a swallowed, forced or vague error (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]

let package = Package(
  name: "HarmonyApp",
  platforms: [.iOS("27.0"), .macOS("27.0")],
  products: [
    // Alight Build links the iOS app's executable from the package's one
    // library product, whose target holds the `@main` app, and builds the
    // executable product SwiftPM makes for the `Harmony` target for the Mac.
    .library(name: "HarmonyiOS", targets: ["HarmonyAppMain"]),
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
    .package(path: "../../../swift-packages/swallowed-error-check"),
    // Harmony Tunnel: Settings > Tunnel writes its credentials, and the Mac
    // app bundles its `harmony-tunnel` as the launch agent.
    .package(path: "../Tunnel"),
  ],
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
        .product(name: "HarmonyTunnelConfiguration", package: "Tunnel", condition: .when(platforms: [.macOS])),
      ],
      resources: [.process("Resources")],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    // The iOS app's `@main`, which Alight Build links into the app.
    .target(
      name: "HarmonyAppMain",
      dependencies: ["HarmonyApp"],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    // The Mac app's `@main`, which Alight Build bundles.
    .executableTarget(
      name: "Harmony",
      dependencies: ["HarmonyApp"],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyAppTests",
      dependencies: [
        "HarmonyApp",
        .product(name: "AlightAccount", package: "alight-account"),
        .product(name: "HarmonyClient", package: "Core"),
        .product(name: "HarmonyCore", package: "Core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "Logging", package: "swift-log"),
        // ThemeMode, which DeviceSettings exposes and the settings tests use.
        .product(name: "AlightUIOutsiderUI", package: "alight-ui"),
      ],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
  ],
  swiftLanguageModes: [.v6]
)
