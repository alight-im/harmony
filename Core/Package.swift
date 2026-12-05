// swift-tools-version: 6.4
import PackageDescription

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
/// SwiftNIO QUIC's API (and so `KwiftDBQUIC`) is gated on.
let quicSettings: [SwiftSetting] = languageSettings + [
  .enableExperimentalFeature("AnyAppleOSAvailability")
]

/// Fails the build on a swallowed, forced or vague error (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]

let package = Package(
  name: "HarmonyCore",
  // `HarmonyClient` needs iOS 18 for @Observable models and
  // `AsyncIteratorProtocol.next(isolation:)`; its data and model packages
  // carry a macOS 26 floor.
  platforms: [.iOS(.v18), .macOS(.v26)],
  products: [
    .library(name: "HarmonyCore", targets: ["HarmonyCore"]),
    .library(name: "HarmonyClient", targets: ["HarmonyClient"]),
  ],
  dependencies: [
    .package(path: "../../../swift-packages/kwift-db"),
    .package(path: "../../../swift-packages/paper-kit"),
    .package(path: "../../../swift-packages/kten"),
    .package(path: "../../../swift-packages/ai-sdk/ai-core"),
    .package(path: "../../../swift-packages/model-board"),
    .package(url: "https://github.com/apple/swift-log.git", from: "1.12.1"),
    .package(url: "https://github.com/apple/swift-crypto.git", "4.0.0" ..< "6.0.0"),
    .package(path: "../../../swift-packages/swallowed-error-check"),
  ],
  targets: [
    .target(
      name: "HarmonyCore",
      dependencies: [
        .product(name: "PaperKit", package: "paper-kit"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "Kten", package: "kten"),
        .product(name: "AI", package: "ai-core"),
        .product(name: "ModelBoard", package: "model-board"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "Crypto", package: "swift-crypto"),
      ],
      // In the program itself: a server never runs with another version's prompts.
      resources: [.embedInCode("Resources")],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    // The apps' data layer: a replica kept in sync over QUIC, typed live
    // queries and mutations, and the observable models the views bind to.
    .target(
      name: "HarmonyClient",
      dependencies: [
        .product(name: "PaperKit", package: "paper-kit"),
        "HarmonyCore",
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
        .product(name: "AI", package: "ai-core"),
        .product(name: "Kten", package: "kten"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "Crypto", package: "swift-crypto"),
      ],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyClientTests",
      dependencies: [
        .product(name: "PaperKit", package: "paper-kit"),
        "HarmonyClient", "HarmonyCore",
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
        .product(name: "AI", package: "ai-core"),
        .product(name: "Kten", package: "kten"),
      ],
      resources: [.copy("Fixtures")],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyCoreTests",
      dependencies: [
        .product(name: "PaperKit", package: "paper-kit"),
        "HarmonyCore",
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "AI", package: "ai-core"),
        .product(name: "ModelBoard", package: "model-board"),
        .product(name: "Kten", package: "kten"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
  ],
  swiftLanguageModes: [.v6]
)
