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
/// SwiftNIO QUIC's API (and so `HarmonyClient`'s transport) is gated on.
let quicSettings: [SwiftSetting] = languageSettings + [
  .enableExperimentalFeature("AnyAppleOSAvailability")
]

/// Fails the build on a swallowed, forced or vague error (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]

/// Harmony Tunnel: the agent that runs Work's tools and model requests on a
/// person's own computer (docs/apps Data, Tunnel). No UI: it builds on its
/// own for macOS, Linux and Windows, and the Mac app embeds the same
/// library and executable rather than a copy.
let package = Package(
  name: "HarmonyTunnel",
  platforms: [.macOS("27.0")],
  products: [
    // The agent, which the Mac app links for Settings > Tunnel.
    .library(name: "HarmonyTunnelAgent", targets: ["HarmonyTunnelAgent"]),
    // Where a tunnel's settings and sign-in live, and how each platform's
    // service manager runs it: what `harmony` needs, without the agent.
    .library(name: "HarmonyTunnelConfiguration", targets: ["HarmonyTunnelConfiguration"]),
    // The agent's process: the Mac app's launch agent, or a standalone
    // service `harmony tunnel install` sets up.
    .executable(name: "harmony-tunnel", targets: ["HarmonyTunnel"]),
  ],
  dependencies: [
    .package(path: "../Core"),
    .package(path: "../Plugins/HSR"),
    .package(path: "../../../swift-packages/kwift-db"),
    .package(path: "../../../swift-packages/kten"),
    .package(path: "../../../swift-packages/alight-account"),
    .package(path: "../../../swift-packages/acs-external"),
    .package(path: "../../../swift-packages/kwift-log"),
    .package(path: "../../../swift-packages/ai-sdk/ai-core"),
    .package(url: "https://github.com/apple/swift-log.git", from: "1.12.1"),
    .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.24.0"),
    .package(url: "https://github.com/apple/swift-nio.git", from: "2.80.0"),
    .package(path: "../../../swift-packages/swallowed-error-check"),
  ],
  targets: [
    .target(
      name: "HarmonyTunnelConfiguration",
      dependencies: [.product(name: "Kten", package: "kten")],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
    // Runs Work's tools on this computer for the tunnel (docs/apps Data, Tunnel).
    .target(
      name: "HarmonyTunnelAgent",
      dependencies: [
        "HarmonyTunnelConfiguration",
        .product(name: "HarmonyClient", package: "Core"),
        .product(name: "HarmonyCore", package: "Core"),
        .product(name: "KwiftDB", package: "kwift-db"),
        .product(name: "KwiftDBQUIC", package: "kwift-db"),
        .product(name: "Kten", package: "kten"),
        // The connections model requests leave this computer on.
        .product(name: "AI", package: "ai-core"),
        .product(name: "AsyncHTTPClient", package: "async-http-client"),
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOFoundationCompat", package: "swift-nio"),
        .product(name: "NIOHTTP1", package: "swift-nio"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "ACSSDK", package: "acs-external"),
        // ACS's answers and string catalog: every ACS failure the plugin
        // meets reaches the script as its own localized message.
        .product(name: "ACSResponses", package: "acs-external"),
        .product(name: "KwiftLog", package: "kwift-log"),
        // A standalone tunnel signs in with the computer's Alight Account in
        // `~/.alight`, as every Alight command-line tool does.
        .product(name: "AlightAccountSessions", package: "alight-account"),
        .product(name: "AlightAccountOutsiderFramework", package: "alight-account"),
      ],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    .executableTarget(
      name: "HarmonyTunnel",
      dependencies: [
        "HarmonyTunnelAgent",
        "HarmonyTunnelConfiguration",
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "Logging", package: "swift-log"),
      ],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyTunnelAgentTests",
      dependencies: [
        "HarmonyTunnelAgent",
        .product(name: "HarmonyCore", package: "Core"),
        .product(name: "HarmonyHSR", package: "HSR"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "ACSSDK", package: "acs-external"),
      ],
      swiftSettings: quicSettings,
      plugins: errorHandling
    ),
    .testTarget(
      name: "HarmonyTunnelConfigurationTests",
      dependencies: ["HarmonyTunnelConfiguration"],
      swiftSettings: languageSettings,
      plugins: errorHandling
    ),
  ],
  swiftLanguageModes: [.v6]
)
