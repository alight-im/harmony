// swift-tools-version: 6.4
import PackageDescription

/// The build plugin that fails a Harmony build on a swallowed error
/// (AGENTS.md, Errors): every `try?` and every empty `catch`.
let package = Package(
  name: "ErrorHandling",
  platforms: [.macOS(.v15)],
  products: [
    .plugin(name: "HarmonyErrorHandling", targets: ["HarmonyErrorHandling"])
  ],
  dependencies: [
    .package(url: "https://github.com/swiftlang/swift-syntax", from: "604.0.0")
  ],
  targets: [
    // Parses each source file and reports every swallowed error.
    .executableTarget(
      name: "harmony-error-check",
      dependencies: [
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "SwiftParser", package: "swift-syntax"),
      ]
    ),
    // Runs the checker over each target's sources before it compiles.
    .plugin(
      name: "HarmonyErrorHandling",
      capability: .buildTool(),
      dependencies: ["harmony-error-check"]
    ),
  ],
  swiftLanguageModes: [.v6]
)
