// swift-tools-version: 6.4
import PackageDescription

/// Fails the build on a swallowed, forced or vague error (AGENTS.md, Errors).
/// Every target of every Harmony package uses it.
let errorHandling: [Target.PluginUsage] = [.plugin(name: "SwallowedErrorCheck", package: "swallowed-error-check")]

let package = Package(
  name: "HarmonyHSR",
  platforms: [.macOS("27.0"), .iOS("27.0")],
  products: [
    .library(name: "HarmonyHSR", targets: ["HarmonyHSR"]),
    // The tool list (PLUGIN_ARCHITECTURE.md, Tool discovery) without the
    // runtime, for the server's Work prompt.
    .library(name: "HSRToolList", targets: ["HSRToolList"]),
    .executable(name: "hsr-package", targets: ["hsr-package"]),
    .executable(name: "KCodeHSR", targets: ["KCodeHSR"]),
    .library(name: "HSRAppPackage", targets: ["HSRAppPackage"]),
    .library(name: "HarmonyLocations", targets: ["HarmonyLocations"]),
    // Text handling for Apps' modules, which link no full Foundation.
    .library(name: "HSRText", targets: ["HSRText"]),
    // Reads an App's script interface from its declared script API.
    .library(name: "HSRScriptInterfaceExtraction", targets: ["HSRScriptInterfaceExtraction"]),
    // The ACS and AWS Apps' plugin logic, for their HSR plugins in the Kit.
    .library(name: "HSRCloudPlugins", targets: ["HSRCloudPlugins"]),
    // The code review adapters' logic (docs/REVIEW.md, Adapters).
    .library(name: "HSRVersionControlAdapters", targets: ["HSRVersionControlAdapters"]),
    .executable(name: "MailHSR", targets: ["MailHSR"]),
    .executable(name: "VideoToolboxHSR", targets: ["VideoToolboxHSR"]),
    .executable(name: "FileToolboxHSR", targets: ["FileToolboxHSR"]),
    // The AWS generator (AWSModels/ → Swift modules and tools).
    .executable(name: "hsr-aws-codegen", targets: ["hsr-aws-codegen"]),
    .library(name: "HSRAWSCodegen", targets: ["HSRAWSCodegen"]),
  ],
  dependencies: [
    // SHA-256 keys of Wasmtime's disk cache (PLUGIN_ARCHITECTURE.md, Engines).
    .package(url: "https://github.com/apple/swift-crypto.git", "4.0.0" ..< "6.0.0"),
    // Wasmtime's prebuilt C API: HSR's only engine, on macOS and glibc Linux.
    .package(path: "../../../../third-party/wasmtime"),
    .package(url: "https://github.com/swiftlang/swift-syntax", from: "604.0.0"),
    .package(path: "../../../../swift-packages/swallowed-error-check"),
    .package(path: "../../../../swift-packages/kten"),
    // The host side's logs; scripts, built for WASI, do not link it.
    .package(path: "../../../../swift-packages/kwift-log"),
    .package(path: "../../../../swift-packages/klist"),
    // ACS's answers and string catalog (the cloud plugins' messages).
    .package(path: "../../../../swift-packages/acs-external"),
  ],
  targets: [
    // The `.hsr` format alone, without the WebAssembly runtime, for the
    // server and the `harmony` CLI (PLUGIN_ARCHITECTURE.md, The `.hsr` file).
    .target(name: "HSRAppPackage", plugins: errorHandling),
    // Where Harmony's files are on a computer, for HSR and the tunnel.
    .target(name: "HarmonyLocations", plugins: errorHandling),
    // What Apps' modules need of full Foundation, without linking it.
    .target(name: "HSRText", plugins: errorHandling),
    .target(name: "HarmonyHSR", dependencies: [
      "HSRText",
      .target(name: "HSRToolList", condition: .when(platforms: [.macOS, .linux])),
      "HSRAppPackage",
      "HarmonyLocations",
      .target(name: "HSRScriptPackage", condition: .when(platforms: [.macOS, .linux])),
      .target(name: "HSRScriptInterfaceExtraction", condition: .when(platforms: [.macOS, .linux])),
      .product(name: "Kten", package: "kten"),
      .product(name: "CWasmtime", package: "wasmtime", condition: .when(platforms: [.macOS, .linux])),
      .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.macOS, .linux])),
      .product(name: "KwiftLog", package: "kwift-log", condition: .when(platforms: [.macOS, .iOS, .linux, .windows, .android])),
    ], swiftSettings: [.enableExperimentalFeature("Extern")], plugins: errorHandling),
    // The base runtime's functions with their headers and descriptions,
    // generated at build time from the script SDK's sources, and its skill.
    .target(
      name: "HSRToolList",
      resources: [.process("Skills")],
      plugins: ["HSRToolListGenerator"] + errorHandling
    ),
    // The files scripts are compiled against, carried in the program: the
    // script SDK's sources, Kten's and ICU's reduced data.
    .target(name: "HSRScriptPackage", plugins: ["HSRScriptPackageGenerator"] + errorHandling),
    .executableTarget(name: "hsr-script-package", plugins: errorHandling),
    .plugin(name: "HSRScriptPackageGenerator", capability: .buildTool(), dependencies: ["hsr-script-package"]),
    // Reads the script SDK's public functions and doc comments.
    .executableTarget(
      name: "hsr-tool-list",
      dependencies: [
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "SwiftParser", package: "swift-syntax"),
      ],
      plugins: errorHandling
    ),
    // Writes an App's `.hsr` file from its modules (PLUGIN_ARCHITECTURE.md,
    // The `.hsr` file).
    .executableTarget(
      name: "hsr-package",
      dependencies: [
        "HSRAppPackage", "HSRAppManifest", "HSRScriptInterfaceExtraction", "HSRAWSCodegen",
        .product(name: "Kten", package: "kten"), .product(name: "KwiftLog", package: "kwift-log"),
      ],
      plugins: errorHandling
    ),
    // KCode uses the HSR host process capability without the UI kit.
    .executableTarget(
      name: "KCodeHSR",
      dependencies: ["HarmonyHSR"],
      linkerSettings: [
        .linkedLibrary("wasi-emulated-signal", .when(platforms: [.wasi])),
        .linkedLibrary("wasi-emulated-mman", .when(platforms: [.wasi])),
      ],
      plugins: errorHandling + [.plugin(name: "UnsafeCodeCheck", package: "swallowed-error-check")]),
    // An App folder's `App.klist` (PLUGIN_ARCHITECTURE.md, Writing App.klist),
    // read with the shared klist reader, swift-packages/klist.
    .target(name: "HSRAppManifest", dependencies: [.product(name: "Klist", package: "klist")], plugins: errorHandling),
    // Extracts an App's script interface (PLUGIN_ARCHITECTURE.md, Script
    // interfaces) from the public script API it declares in Swift.
    .target(
      name: "HSRScriptInterfaceExtraction",
      dependencies: [
        "HSRAppPackage",
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "SwiftParser", package: "swift-syntax"),
      ],
      plugins: errorHandling
    ),
    // The ACS SDK capability and the AWS CLI adapter share script records
    // with the runtime. Neither requires KiOS to run its plugin tests.
    .target(
      name: "HSRCloudPlugins",
      dependencies: [
        "HarmonyHSR", "HSRAWSCatalog", "HSRText", .product(name: "Kten", package: "kten"),
        .product(name: "ACSResponses", package: "acs-external"),
      ],
      plugins: errorHandling),
    // The Cairn, GitHub and Git Apps' code review adapters (docs/REVIEW.md,
    // Adapters): their command lines' arguments and the reading of their
    // answers into Harmony's model. Here rather than in the Kit, like the
    // cloud plugins, so their tests need no Kios.
    .target(name: "HSRVersionControlAdapters", dependencies: ["HarmonyHSR", "HSRText"], plugins: errorHandling),
    .executableTarget(
      name: "MailHSR", dependencies: ["HarmonyHSR"],
      linkerSettings: [
        .linkedLibrary("wasi-emulated-signal", .when(platforms: [.wasi])),
        .linkedLibrary("wasi-emulated-mman", .when(platforms: [.wasi])),
      ],
      plugins: errorHandling + [.plugin(name: "UnsafeCodeCheck", package: "swallowed-error-check")]
    ),
    .executableTarget(
      name: "VideoToolboxHSR", dependencies: ["HarmonyHSR"],
      linkerSettings: [
        .linkedLibrary("wasi-emulated-signal", .when(platforms: [.wasi])),
        .linkedLibrary("wasi-emulated-mman", .when(platforms: [.wasi])),
      ],
      plugins: errorHandling + [.plugin(name: "UnsafeCodeCheck", package: "swallowed-error-check")]
    ),
    .executableTarget(
      name: "FileToolboxHSR", dependencies: ["HarmonyHSR"],
      linkerSettings: [
        .linkedLibrary("wasi-emulated-signal", .when(platforms: [.wasi])),
        .linkedLibrary("wasi-emulated-mman", .when(platforms: [.wasi])),
      ],
      plugins: errorHandling + [.plugin(name: "UnsafeCodeCheck", package: "swallowed-error-check")]
    ),
    // What the AWS generator and the AWS App's plugin share: the call
    // settings' keys and which operations are destructive.
    // No error-check plugin: hsr-aws-codegen builds this target for the host
    // too, and both builds would write one plugin output, failing iOS builds;
    // it has no `catch` to check.
    .target(name: "HSRAWSCatalog"),
    // Generates the AWS App's script interface from botocore's models pinned
    // in AWSModels/: one group per service, one function per operation.
    .target(name: "HSRAWSCodegen", dependencies: ["HSRAWSCatalog", "HSRAppPackage"], plugins: errorHandling),
    .executableTarget(
      name: "hsr-aws-codegen",
      dependencies: ["HSRAWSCodegen", "HSRAppPackage", .product(name: "Kten", package: "kten")],
      plugins: errorHandling),
    // Makes the English-only ICU data scripts link (ScriptSupport/HSRICUData).
    .executableTarget(name: "hsr-icu-data", plugins: errorHandling),
    .plugin(
      name: "HSRToolListGenerator",
      capability: .buildTool(),
      dependencies: ["hsr-tool-list"]
    ),
    .testTarget(
      name: "HarmonyHSRTests",
      dependencies: [
        "HarmonyHSR", "HSRAppPackage", "HSRScriptInterfaceExtraction", "HSRScriptPackage",
        .product(name: "Kten", package: "kten"),
        // Wasmtime's `wasmtime_wat2wasm` turns the tests' text modules into binaries.
        .product(name: "CWasmtime", package: "wasmtime", condition: .when(platforms: [.macOS, .linux])),
      ],
      plugins: errorHandling),
    .testTarget(name: "HSRTextTests", dependencies: ["HSRText"], plugins: errorHandling),
    .testTarget(
      name: "AppBuildTests",
      dependencies: ["hsr-package", "HSRAppPackage", .product(name: "Kten", package: "kten")],
      plugins: errorHandling),
    .testTarget(
      name: "HSRScriptInterfaceTests",
      dependencies: [
        "HSRScriptInterfaceExtraction", "HSRAppPackage", "HSRAppManifest", .product(name: "Kten", package: "kten"),
      ],
      plugins: errorHandling),
    .testTarget(
      name: "HSRAWSCodegenTests", dependencies: ["HSRAWSCodegen", "HSRAWSCatalog"], plugins: errorHandling),
    .testTarget(
      name: "HSRVersionControlAdaptersTests", dependencies: ["HSRVersionControlAdapters", "HarmonyHSR"],
      plugins: errorHandling),
    .testTarget(
      name: "HSRCloudPluginsTests", dependencies: ["HSRCloudPlugins", "HarmonyHSR", .product(name: "Kten", package: "kten"), .product(name: "ACSResponses", package: "acs-external")],
      resources: [.copy("Fixtures")], plugins: errorHandling),
  ],
  swiftLanguageModes: [.v6]
)
