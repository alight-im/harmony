import Foundation
import HSRAppPackage

/// The toolset changes every module's compilation. Keep plugin and Helper
/// products separate from UI builds, which require full Foundation.
struct WasmProduct {
  let arguments: [String]
  let scratch: URL
  private let file: String

  init(file: String, kit: URL, scratch: URL, jobs: Int? = nil) throws {
    let name = String(file.dropLast(".wasm".count))
    guard file.hasSuffix(".wasm"), HSRAppPackage.isValidID(name), !name.hasPrefix("-") else {
      throw AppBuildError.invalidName(file)
    }
    let plugin = name.hasSuffix("HSR")
    // Headless products in the runtime package have no UI dependencies.
    // SwiftPM workspace state is per root, even when both use the same toolset.
    let runtime = kit.deletingLastPathComponent().appending(path: "HSR", directoryHint: .isDirectory)
    let headless = plugin && FileManager.default.fileExists(
      atPath: runtime.appending(path: "Sources/\(name)/main.swift").path)
    let package = headless ? runtime : kit
    let output = plugin ? scratch.appending(path: headless ? "runtime-plugins" : "plugins") : scratch
    var flags = [
      "build", "--package-path", package.path, "--swift-sdk", "swift-6.4.2-RELEASE_wasm",
      "-Xcc", "-D_WASI_EMULATED_SIGNAL", "-Xcc", "-D_WASI_EMULATED_MMAN",
    ]
    if let jobs { flags += ["--jobs", String(jobs)] }
    if plugin { flags += ["--toolset", kit.appending(path: "scripts/plugin-toolset.json").path] }
    arguments = flags + ["--product", name, "-c", "release", "--scratch-path", output.path]
    self.scratch = output
    self.file = file
  }

  /// Swift Build and the native SwiftPM driver use different output trees.
  func binary(query: ([String]) throws -> String) throws -> URL {
    let path = try query(arguments + ["--show-bin-path"]).trimmingCharacters(in: .newlines)
    guard (path as NSString).isAbsolutePath, !path.contains(where: \.isNewline) else {
      throw AppBuildError.binaryDirectory
    }
    return URL(filePath: path, directoryHint: .isDirectory).appending(path: file)
  }
}

/// Resolves the compiler only when a module actually needs building.
struct WasmToolchain {
  private let swift: URL
  private let objcopy: URL

  init(environment: [String: String]) throws {
    let tools = BuildTools(environment: environment)
    swift = try tools.executable("swift", override: "HARMONY_SWIFT_EXECUTABLE")
    let version = try BuildTools.run(swift, ["--version"], capture: true)
    guard version.contains(/(^|\s)Swift\s+version\s+6\.4\.2(\s|$)/) else {
      throw AppBuildError.compiler(version.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    objcopy = try tools.executable("llvm-objcopy", override: "HARMONY_LLVM_OBJCOPY_EXECUTABLE", beside: swift)
  }

  func build(_ product: WasmProduct, to destination: URL) throws {
    try BuildTools.run(swift, product.arguments)
    let binary = try product.binary { try BuildTools.run(swift, $0, capture: true) }
    // The linker leaves autolink entries behind even with --strip-all.
    try BuildTools.run(objcopy, [
      "--strip-all", "--remove-section=.swift1_autolink_entries", binary.path, destination.path,
    ])
  }
}
