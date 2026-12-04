// swift-tools-version: 6.4
import PackageDescription

/// Harmony's release version, the same in every Harmony package. CI
/// releases it when it names the current release week (RELEASES.md).
let version: String = "26.10.4"

/// The messages between a Harmony app (a plugin, compiled to Wasm) and the
/// Harmony host that shows it. Both sides depend on this package alone; the
/// host never imports Kios. See docs/PLUGINS.md.
///
/// Fails the build on a swallowed, forced or vague error (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]

let package = Package(
  name: "HarmonyPluginWire",
  platforms: [.iOS("27.0"), .macOS("27.0")],
  products: [.library(name: "HarmonyPluginWire", targets: ["HarmonyPluginWire"])],
  dependencies: [
    .package(path: "../../../../swift-packages/kten"),
    .package(path: "../../../../swift-packages/swallowed-error-check"),
  ],
  targets: [
    .target(
      name: "HarmonyPluginWire",
      dependencies: [.product(name: "Kten", package: "kten")],
      swiftSettings: [
        .enableUpcomingFeature("ExistentialAny"),
        .enableUpcomingFeature("MemberImportVisibility"),
      ],
      plugins: errorHandling
    ),
    .testTarget(name: "HarmonyPluginWireTests", dependencies: ["HarmonyPluginWire"], plugins: errorHandling),
  ],
  swiftLanguageModes: [.v6]
)
