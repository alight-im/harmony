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

/// Fails the build on `try?` and on an empty `catch` (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "HarmonyErrorHandling", package: "ErrorHandling")]

let package = Package(
  name: "HarmonyTools",
  platforms: [.macOS("27.0")],
  products: [
    .executable(name: "harmony", targets: ["harmony"]),
    .executable(name: "harmony-migrate", targets: ["harmony-migrate"]),
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
    .package(path: "../Core"),
    .package(path: "../../../swift-packages/kwift-db"),
    .package(path: "ErrorHandling"),
    .package(path: "../Plugins/HSR"),
    .package(path: "../../../swift-packages/kten"),
    .package(url: "https://github.com/apple/swift-crypto.git", "4.0.0" ..< "6.0.0"),
  ],
  targets: [
    // Everything the tool does: settings, process control, builds, bundles,
    // the box, publishing Apps.
    .target(
      name: "HarmonyManagement",
      dependencies: [
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
        .product(name: "HarmonyCore", package: "core"),
        .product(name: "HSRAppPackage", package: "hsr"),
        .product(name: "HSRToolList", package: "hsr"),
        .product(name: "Kten", package: "kten"),
        .product(name: "Crypto", package: "swift-crypto"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    // `harmony`, the command line over HarmonyManagement (docs/CLI.md).
    .executableTarget(
      name: "harmony",
      dependencies: [
        "HarmonyManagement",
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
        .product(name: "HarmonyCore", package: "core"),
        .product(name: "HarmonyClient", package: "core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    // Brings a V1 store (the C++ core's text logs) into a V2 database and
    // file store, and checks the result (docs/DATA.md, Migration from V1).
    .target(
      name: "HarmonyMigration",
      dependencies: [
        .product(name: "HarmonyCore", package: "core"),
        .product(name: "KwiftDB", package: "kwift-db"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    // The command line over HarmonyMigration.
    .executableTarget(
      name: "harmony-migrate",
      dependencies: [
        "HarmonyMigration",
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyMigrationTests",
      dependencies: [
        "HarmonyMigration",
        .product(name: "HarmonyCore", package: "core"),
        .product(name: "KwiftDB", package: "kwift-db"),
      ],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyManagementTests",
      dependencies: ["HarmonyManagement"],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
  ],
  swiftLanguageModes: [.v6]
)
