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

/// Fails the build on a swallowed, forced or vague error (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]

let package = Package(
  name: "HarmonyServer",
  // KwiftDB's QUIC transport (SwiftNIO QUIC) needs macOS 27.
  platforms: [.macOS("27.0")],
  products: [
    .executable(name: "harmonyd", targets: ["HarmonyServer"]),
    .executable(name: "harmony-migrations", targets: ["HarmonyMigrationsCommand"]),
    .executable(name: "harmony-database-repair", targets: ["HarmonyDatabaseRepairCommand"]),
    .library(name: "HarmonyWorker", targets: ["HarmonyWorker"]),
  ],
  dependencies: [
    .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
    .package(url: "https://github.com/apple/swift-log.git", from: "1.12.1"),
    .package(url: "https://github.com/apple/swift-crypto.git", "4.0.0" ..< "6.0.0"),
    .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.13.0"),
    .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.24.0"),
    .package(url: "https://github.com/apple/swift-nio.git", from: "2.80.0"),
    // The certificate the loopback QUIC tests make.
    .package(url: "https://github.com/apple/swift-certificates.git", from: "1.21.1"),
    .package(url: "https://github.com/apple/swift-asn1.git", from: "1.7.4"),
    .package(path: "../Core"),
    .package(path: "../../../swift-packages/kwift-db"),
    .package(path: "../../../swift-packages/ai-sdk/ai-core"),
    .package(path: "../../../swift-packages/ai-sdk/openai"),
    .package(path: "../../../swift-packages/ai-sdk/anthropic"),
    .package(path: "../../../swift-packages/ai-subscriptions"),
    // Claude and Devin subscription logins: private, never mirrored.
    .package(path: "../../../swift-packages/ai-subscriptions-internal"),
    // The second copy of chosen conversations: private, never mirrored.
    .package(path: "../../harmony-functions"),
    .package(path: "../../../swift-packages/kten"),
    // Logging (docs: Logging): events to standard error and the spool, and
    // the crash handler.
    .package(path: "../../../swift-packages/kwift-log"),
    .package(path: "../../../swift-packages/ai-sdk/openrouter"),
    .package(path: "../../../swift-packages/model-board"),
    .package(path: "../Plugins/HSR"),
    .package(path: "../../../swift-packages/swallowed-error-check"),
    .package(path: "../../../swift-packages/alight-delegation"),
    .package(path: "../../../swift-packages/alight-account"),
    // The live config client: settings that change while the server runs.
    .package(path: "../../../swift-packages/acs-external"),
  ],
  targets: [
    // Verifies Alight Account sign-in tokens and outside providers' ID tokens, on swift-crypto so it runs everywhere.
    .target(
      name: "HarmonyAuth",
      dependencies: [
        .product(name: "AlightTokens", package: "alight-account"),
        .product(name: "AlightDelegation", package: "alight-delegation"),
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "CryptoExtras", package: "swift-crypto"),
        .product(name: "Logging", package: "swift-log"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    // Answers queued commands: the part of the server that runs models.
    .target(
      name: "HarmonyWorker",
      dependencies: [
        .product(name: "HarmonyCore", package: "core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
        .product(name: "AI", package: "ai-core"),
        .product(name: "ModelBoard", package: "model-board"),
        .product(name: "Kten", package: "kten"),
        .product(name: "Logging", package: "swift-log"),
        // Names a secret's keys by SHA-256 fingerprint, never by value (SecretKeys).
        .product(name: "Crypto", package: "swift-crypto"),
        // The HSR functions a Work reply's prompt names (PLUGIN_ARCHITECTURE.md, Tool discovery).
        .product(name: "HSRToolList", package: "hsr"),
        .product(name: "ACSConfiguration", package: "acs-external"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "HarmonyMigrationsCommand",
      dependencies: [
        .product(name: "HarmonyCore", package: "core"),
        .product(name: "KwiftDB", package: "kwift-db"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "HarmonyDatabaseRepairCommand",
      dependencies: [
        .product(name: "KwiftDB", package: "kwift-db"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "HarmonyServer",
      dependencies: [
        .product(name: "KwiftLog", package: "kwift-log"),
        .product(name: "KwiftLogSwiftLog", package: "kwift-log"),
        .product(name: "ACSConfiguration", package: "acs-external"),
        "HarmonyWorker",
        "HarmonyAuth",
        .product(name: "AlightDelegation", package: "alight-delegation"),
        .product(name: "Hummingbird", package: "hummingbird"),
        .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
        .product(name: "UnixSignals", package: "swift-service-lifecycle"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "HarmonyCore", package: "core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
        .product(name: "AIOpenAI", package: "openai"),
        .product(name: "AIAnthropic", package: "anthropic"),
        .product(name: "AISubscriptions", package: "ai-subscriptions"),
        .product(name: "AISubscriptionsInternal", package: "ai-subscriptions-internal"),
        .product(name: "ConversationMirror", package: "harmony-functions"),
        .product(name: "AsyncHTTPClient", package: "async-http-client"),
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOHTTP1", package: "swift-nio"),
        .product(name: "NIOFoundationCompat", package: "swift-nio"),
        .product(name: "AIOpenRouter", package: "openrouter"),
        .product(name: "ModelBoard", package: "model-board"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyWorkerTests",
      dependencies: [
        "HarmonyWorker",
        .product(name: "ACSConfiguration", package: "acs-external"),
        .product(name: "HarmonyClient", package: "core"),
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "SwiftASN1", package: "swift-asn1"),
        .product(name: "X509", package: "swift-certificates"),
        .product(name: "HarmonyCore", package: "core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "AI", package: "ai-core"),
        .product(name: "ModelBoard", package: "model-board"),
        .product(name: "AIAnthropic", package: "anthropic"),
        .product(name: "Kten", package: "kten"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyAuthTests",
      dependencies: [
        "HarmonyAuth",
        .product(name: "AlightTokens", package: "alight-account"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "CryptoExtras", package: "swift-crypto"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
  ],
  swiftLanguageModes: [.v6]
)
