// swift-tools-version: 6.4
import PackageDescription

/// Harmony's release version, the same in every Harmony package. CI
/// releases it when it names the current release week (RELEASES.md).
let version: String = "26.10.4"

/// What a Harmony app (plugin) is written with: KwiftUI views, resolved by Kios
/// and sent to the Harmony host as `HarmonyPluginWire` trees and patches.
/// Plugins build for Wasm with the swift-6.4.2 toolchain and its wasm SDK:
///
///     swift build --swift-sdk swift-6.4.2-RELEASE_wasm --product HarmonyPluginSample -c release
///     swift build --swift-sdk swift-6.4.2-RELEASE_wasm --product Aven -c release
///
/// The kit also builds for macOS, where its tests run. See docs/PLUGINS.md.
///
/// Fails the build on a swallowed, forced or vague error (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]

/// The WASI emulation libraries the apps' modules link. Only for WASI: on the
/// command line (`-Xlinker`) they also reached host tools such as the
/// error-handling plugin's, whose macOS link then failed.
let wasiEmulation: [LinkerSetting] = [
  .linkedLibrary("wasi-emulated-signal", .when(platforms: [.wasi])),
  .linkedLibrary("wasi-emulated-mman", .when(platforms: [.wasi])),
]

let package = Package(
  name: "HarmonyPluginKit",
  platforms: [.macOS("27.0")],
  products: [
    .library(name: "HarmonyPluginKit", targets: ["HarmonyPluginKit"]),
    .executable(name: "HarmonyPluginSample", targets: ["HarmonyPluginSample"]),
    .executable(name: "SwiftToolsHSR", targets: ["SwiftToolsHSR"]),
    .executable(name: "CargoHSR", targets: ["CargoHSR"]),
    .executable(name: "ClockHSR", targets: ["ClockHSR"]),
    .executable(name: "CairnHSR", targets: ["CairnHSR"]),
    .executable(name: "GitHubHSR", targets: ["GitHubHSR"]),
    .executable(name: "GitHSR", targets: ["GitHSR"]),
    .executable(name: "HarmonyServerHSR", targets: ["HarmonyServerHSR"]),
    .executable(name: "Aven", targets: ["Aven"]),
    .executable(name: "AvenHSR", targets: ["AvenHSR"]),
    .executable(name: "BoardsHSR", targets: ["BoardsHSR"]),
    .executable(name: "MeshScaleHSR", targets: ["MeshScaleHSR"]),
    .executable(name: "AlightBuildHSR", targets: ["AlightBuildHSR"]),
    .executable(name: "AlightAccountHSR", targets: ["AlightAccountHSR"]),
    .executable(name: "ACSHSR", targets: ["ACSHSR"]),
    .executable(name: "AWSHSR", targets: ["AWSHSR"]),
  ],
  dependencies: [
    .package(path: "../Wire"),
    .package(path: "../../../../kios/KwiftUI"),
    .package(path: "../../../../kios/KSwiftUICore"),
    .package(path: "../HSR"),
    .package(path: "../../../../swift-packages/swallowed-error-check"),
  ],
  targets: [
    .target(
      name: "HarmonyPluginKit",
      dependencies: [
        .product(name: "HarmonyPluginWire", package: "Wire"),
        .product(name: "KwiftUI", package: "KwiftUI"),
        .product(name: "KSwiftUICore", package: "KSwiftUICore"),
        .product(name: "HarmonyHSR", package: "HSR"),
      ],
      swiftSettings: [.enableExperimentalFeature("Extern")],
      plugins: errorHandling
    ),
    // The sample app: a counter, a toggle, a text field and a list; it also
    // answers the transport benchmark's pings.
    .executableTarget(
      name: "HarmonyPluginSample",
      dependencies: [
        "HarmonyPluginKit",
        .product(name: "KwiftUI", package: "KwiftUI"),
      ],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    // The HSR plugins of Swift Tools, Cargo and Cairn (PLUGIN_ARCHITECTURE.md,
    // Harmony's Apps): typed operations run as host processes.
    .executableTarget(
      name: "SwiftToolsHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "CargoHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "ClockHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "CairnHSR",
      dependencies: [
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "HSRVersionControlAdapters", package: "HSR"),
      ],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    // The GitHub and Git Apps' HSR plugins: code review adapters only
    // (docs/REVIEW.md, GitHub, Git).
    .executableTarget(
      name: "GitHubHSR",
      dependencies: [
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "HSRVersionControlAdapters", package: "HSR"),
      ],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "GitHSR",
      dependencies: [
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "HSRVersionControlAdapters", package: "HSR"),
      ],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    // Internal maker-only access to the `harmony server` CLI; never part of
    // the public Harmony Apps release set.
    .executableTarget(
      name: "HarmonyServerHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    // Aven, the chat for agents (PLUGIN_ARCHITECTURE.md, Aven): its UI and
    // its HSR plugin share the rooms in its App data.
    .executableTarget(
      name: "Aven",
      dependencies: [
        "HarmonyPluginKit",
        .product(name: "HarmonyPluginWire", package: "Wire"),
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "KwiftUI", package: "KwiftUI"),
      ],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "AvenHSR",
      dependencies: [
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "HSRText", package: "HSR"),
        .product(name: "HarmonyPluginWire", package: "Wire"),
      ],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    // Alight organization channels and threads use an account-bound tunnel capability.
    .executableTarget(
      name: "BoardsHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    // MeshScale, the WireGuard mesh: its HSR plugin runs `meshscale` host
    // processes, credentials through the process's environment.
    .executableTarget(
      name: "MeshScaleHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    // Alight Build's HSR plugin: the machine's `alight`, for the
    // `HSRAlightBuild` script module.
    .executableTarget(
      name: "AlightBuildHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "AlightAccountHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling + [.plugin(name: "UnsafeCodeCheck", package: "swallowed-error-check")]
    ),
    // ACS uses the native SDK capability and AWS uses its CLI adapter.
    .executableTarget(
      name: "ACSHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR"), .product(name: "HSRCloudPlugins", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "AWSHSR",
      dependencies: [.product(name: "HarmonyHSR", package: "HSR"), .product(name: "HSRCloudPlugins", package: "HSR")],
      linkerSettings: wasiEmulation,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyPluginKitTests",
      dependencies: [
        "HarmonyPluginKit",
        .product(name: "HarmonyPluginWire", package: "Wire"),
        .product(name: "KwiftUI", package: "KwiftUI"),
      ],
      plugins: errorHandling
    ),
  ],
  swiftLanguageModes: [.v6]
)
