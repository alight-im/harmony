import Foundation
import HSRAppPackage
import HarmonyHSR
import Kten
import Testing
import WAT

@Suite("HSR prebuilt plugin registry")
struct HSRPluginRegistryTests {
  @Test("loads an installed .hsr's plugin only for the invocation and never compiles it")
  func loadsPrebuiltModule() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
      do {
        try FileManager.default.removeItem(at: root)
      } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }

    let wasm = try wat2wasm("""
      (module (func (export "hsr_run") (result i32) i32.const 42))
      """)
    let package = HSRAppPackage(
      id: "notion", name: "Notion", version: "1.0.0", summary: "Read and manage pages",
      description: "Pages in a tree.", developer: "Sunday", plugin: Data(wasm))
    try KtenEncoder().encode(package).write(to: root.appending(path: "Notion.hsr"))

    let registry = HSRPluginRegistry(directory: root)
    #expect(await registry.loadedPluginIDs.isEmpty)
    #expect(try await registry.invoke("notion", export: "hsr_run") == 42)
    #expect(await registry.loadedPluginIDs.isEmpty)
  }

  @Test("refuses an App that is not installed")
  func refusesMissingApp() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: root) } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    #expect(throws: HSRAppPackageError.notInstalled("alight")) {
      try HSRPluginRegistry.package("alight", in: root)
    }
  }
}
