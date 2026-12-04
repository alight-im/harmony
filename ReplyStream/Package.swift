// swift-tools-version: 6.4
import PackageDescription

/// A reply while it is written: the server relays each chunk to the devices
/// watching, keeps enough to catch a late or reconnecting one up, and the
/// finished message is saved once.
let package = Package(
  name: "HarmonyReplyStream",
  platforms: [.macOS("27.0"), .iOS("27.0")],
  products: [
    .library(name: "ReplyStream", targets: ["ReplyStream"]),
    .library(name: "ReplyStreamServer", targets: ["ReplyStreamServer"]),
  ],
  dependencies: [
    .package(path: "../../../swift-packages/swallowed-error-check"),
    .package(path: "../../../swift-packages/kten"),
    .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
    .package(url: "https://github.com/apple/swift-log.git", from: "1.12.1"),
  ],
  targets: [
    // What a device needs: the events, their wire form and the follower.
    .target(name: "ReplyStream", plugins: [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]),
    .target(
      name: "ReplyStreamServer",
      dependencies: [
        "ReplyStream",
        .product(name: "Hummingbird", package: "hummingbird"),
        .product(name: "Kten", package: "kten"),
        .product(name: "Logging", package: "swift-log"),
      ],
      plugins: [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]
    ),
    .testTarget(
      name: "ReplyStreamTests",
      dependencies: ["ReplyStream", "ReplyStreamServer", .product(name: "HummingbirdTesting", package: "hummingbird")]
    ),
  ],
  swiftLanguageModes: [.v6]
)
