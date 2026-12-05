import Foundation
import HSRAppPackage
import Kten
import Testing
@testable import hsr_package

@Suite("Build Harmony Apps")
struct AppBuildTests {
  @Test("Headless plugins use the runtime package and preserve the Kit's Wasm toolset")
  func headlessPlugin() throws {
    let runtime = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let kit = runtime.deletingLastPathComponent().appending(path: "Kit", directoryHint: .isDirectory)
    let scratch = URL.temporaryDirectory.appending(path: "output")
    let headless = try WasmProduct(file: "KCodeHSR.wasm", kit: kit, scratch: scratch)
    let plugin = try WasmProduct(file: "DemoHSR.wasm", kit: kit, scratch: scratch)
    #expect(headless.arguments.contains(runtime.path))
    #expect(headless.arguments.contains(kit.appending(path: "scripts/plugin-toolset.json").path))
    #expect(plugin.arguments.contains(kit.path))
    #expect(headless.scratch != plugin.scratch)
  }

  @Test("Only plugins use the reduced toolset and they have a separate dependency build")
  func toolsets() throws {
    let kit = URL.temporaryDirectory.appending(path: "Kit")
    let scratch = URL.temporaryDirectory.appending(path: "output")
    let plugin = try WasmProduct(file: "DemoHSR.wasm", kit: kit, scratch: scratch)
    let ui = try WasmProduct(file: "Demo.wasm", kit: kit, scratch: scratch)
    #expect(plugin.arguments.contains("--toolset"))
    #expect(!ui.arguments.contains("--toolset"))
    #expect(plugin.scratch != ui.scratch)
    #expect(throws: AppBuildError.self) {
      try WasmProduct(file: "../Demo.wasm", kit: kit, scratch: scratch)
    }
  }

  @Test("Limit the compiler for both plugin and UI products", arguments: ["DemoHSR.wasm", "Demo.wasm"])
  func compilerJobs(file: String) async throws {
    let root = URL.temporaryDirectory
    let product = try WasmProduct(file: file, kit: root, scratch: root, jobs: 2)
    let option = try #require(product.arguments.firstIndex(of: "--jobs"))
    #expect(product.arguments.dropFirst(option + 1).first == "2")
    await #expect(throws: AppBuildError.self) {
      try await AppBuild.run([root.path, "--jobs", "0"], environment: [:])
    }
  }

  @Test("The Wasm file is taken from the output directory reported for the same SDK and product")
  func binaryDirectory() throws {
    let root = URL.temporaryDirectory
    let plugin = try WasmProduct(file: "DemoHSR.wasm", kit: root, scratch: root)
    let folder = root.appending(path: "Build Products/Release-webassembly-wasm32")
    let binary = try plugin.binary { arguments in
      #expect(arguments == plugin.arguments + ["--show-bin-path"])
      return "\(folder.path)\n"
    }
    #expect(binary == folder.appending(path: "DemoHSR.wasm"))
    #expect(throws: AppBuildError.self) {
      try plugin.binary { _ in "" }
    }
  }

  @Test("Repackaging ignores stale builds, skips internal Apps unless named and rebuilds only selected files")
  func repackage() async throws {
    let files = FileManager.default
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let kit = root.appending(path: "Kit")
    let scratch = root.appending(path: "output")
    let built = scratch.appending(path: "built")
    try files.createDirectory(at: built, withIntermediateDirectories: true)
    defer {
      do { try files.removeItem(at: root) } catch {
        Issue.record("Could not remove the test build at \(root.path): \(error)")
      }
    }

    let plugin = Data([0, 97, 115, 109, 1, 0, 0, 0])
    for name in ["Demo", "Private"] {
      let app = kit.appending(path: "Apps/\(name)")
      try files.createDirectory(at: app, withIntermediateDirectories: true)
      let manifest = """
        <?xml version="1.0" encoding="UTF-8"?>
        <klist version="1"><dict>
          <string key="Identifier">\(name.lowercased())</string>
          <string key="Name">\(name)</string>
          <string key="Summary">Updated</string>
          <string key="Category">Design Tools</string>
          <string key="Description">Description.md</string>
          <true key="HarmonyRelease"/>
          <string key="Plugin">\(name)HSR.wasm</string>
          \(name == "Private" ? #"<true key="Internal"/>"# : "")
        </dict></klist>
        """
      try Data(manifest.utf8).write(to: app.appending(path: "App.klist"))
      try Data(name.utf8).write(to: app.appending(path: "Description.md"))
      let package = HSRAppPackage(
        id: name.lowercased(), name: name, version: "2026.1.1", summary: "Old", description: name, plugin: plugin)
      try KtenEncoder().encode(package).write(to: root.appending(path: "\(package.id).hsr"))
      try Data("stale".utf8).write(to: built.appending(path: "\(name)HSR.wasm"))
    }

    var settings = [
      "HARMONY_APPS_FROM": root.path, "HARMONY_WASM_SCRATCH": scratch.path,
      "HARMONY_APPS_REBUILD": "PrivateHSR.wasm", "HARMONY_RELEASE_PATCH": "2",
    ]
    try await AppBuild.run([kit.path, "--jobs", "2"], environment: settings)
    let data = try Data(contentsOf: scratch.appending(path: "Demo.hsr"))
    let demo = try KtenDecoder().decode(HSRAppPackage.self, from: data)
    #expect(demo.plugin == plugin)
    #expect(demo.summary == "Updated")
    #expect(demo.category == "Design Tools")
    #expect(demo.isInternal == false)
    for invalid in ["", "Installed", " Service", "News\nToday", String(repeating: "x", count: 41)] {
      var malformed = demo
      malformed.category = invalid
      #expect(throws: HSRAppPackageError.self) { try malformed.validate() }
    }
    #expect(demo.version.hasSuffix(".2"))
    let privateApp = scratch.appending(path: "Private.hsr")
    #expect(!files.fileExists(atPath: privateApp.path))

    // No compiler on PATH: only an explicit rebuild requires one.
    await #expect(throws: AppBuildError.self) {
      try await AppBuild.run([kit.path, "Private"], environment: settings)
    }
    settings.removeValue(forKey: "HARMONY_APPS_REBUILD")
    try await AppBuild.run([kit.path, "Private"], environment: settings)
    let restricted = try KtenDecoder().decode(HSRAppPackage.self, from: Data(contentsOf: privateApp))
    #expect(restricted.isInternal == true)
  }
}
