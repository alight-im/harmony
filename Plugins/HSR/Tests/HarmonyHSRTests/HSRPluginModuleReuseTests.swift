import Foundation
import HSRAppPackage
import HarmonyHSR
import Kten
import Testing

/// App modules are parsed once per version of their `.hsr` file and then
/// reused for later operations (PLUGIN_ARCHITECTURE.md, Loading modules).
@Suite("HSR App module reuse")
struct HSRPluginModuleReuseTests {
  /// Writes an App whose plugin starts and exports nothing else, so an
  /// operation loads it and then fails the ABI check.
  private func install(_ id: String, in folder: URL, version: String) throws {
    let wasm = try wat2wasm("(module (func (export \"_start\")) (memory (export \"memory\") 1))")
    let package = HSRAppPackage(
      id: id, name: "Notion", version: version, summary: "Read and manage pages",
      description: "Pages in a tree.", plugin: Data(wasm))
    try KtenEncoder().encode(package).write(to: folder.appending(path: "\(id).hsr"))
  }

  @Test("a run parses an App's module once and parses it again after the file changes")
  func parsesOncePerFileVersion() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: root) } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    try install("notion", in: root, version: "1.0.0")
    let session = HSRPluginModuleSession(known: [:])
    func call() {
      #expect(throws: HSRWasmError.invalidAppPluginABI) {
        try HSRPluginRegistry.call(
          appID: "notion", component: .plugin, operation: "pages.list", payload: Data(),
          directory: root, modules: session, hostCall: { $0 })
      }
    }
    call()
    let first = try #require(session.loaded.values.first)
    call()
    #expect(session.loaded.count == 1)
    #expect(session.loaded.values.first?.identity == first.identity, "the second call reused the module")

    // A new version of the file (another size) is parsed again.
    try install("notion", in: root, version: "1.0.10")
    call()
    #expect(session.loaded.count == 1)
    #expect(session.loaded.values.first?.identity != first.identity)
  }

  @Test("an App that answers in another encoding is named, not reported as unreadable bytes")
  func answersInAnotherEncoding() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: root) } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    // Answers every operation with the JSON `{"payload":null}`.
    let wasm = try wat2wasm(
      """
      (module
        (memory (export "memory") 40)
        (global $next (mut i32) (i32.const 1024))
        (data (i32.const 0) "{\\22payload\\22:null}")
        (func (export "_start"))
        (func (export "hsr_alloc") (param $count i32) (result i32)
          (local $start i32)
          (local.set $start (global.get $next))
          (global.set $next (i32.add (global.get $next) (local.get $count)))
          (local.get $start))
        (func (export "hsr_free") (param i32))
        (func (export "hsr_receive") (param i32 i32 i32 i32) (result i32)
          (memory.copy (local.get 2) (i32.const 0) (i32.const 16))
          (i32.const 16)))
      """)
    let package = HSRAppPackage(
      id: "notion", name: "Notion", version: "1.0.0", summary: "Read and manage pages",
      description: "Pages in a tree.", plugin: Data(wasm))
    try KtenEncoder().encode(package).write(to: root.appending(path: "notion.hsr"))
    #expect(throws: HSRPluginRegistryError.builtForAnotherHarmony("notion")) {
      try HSRPluginRegistry.call(
        appID: "notion", component: .plugin, operation: "pages.list", payload: Data(),
        directory: root, modules: HSRPluginModuleSession(known: [:]), hostCall: { $0 })
    }
  }

  @Test("the process-wide cache keeps the most recently stored modules")
  func cacheIsBounded() async throws {
    let cache = HSRPluginModuleCache()
    let module = try HSRWasmModule(bytes: Data(try wat2wasm("(module)")))
    let identity = try HSRPluginFileIdentity(URL(filePath: #filePath))
    for index in 0...HSRPluginModuleCache.maximumModules {
      let key = HSRPluginModuleKey(file: URL(filePath: "/apps/\(index).hsr"), component: .plugin)
      await cache.remember([key: HSRPluginModuleEntry(identity: identity, module: module)])
    }
    let kept = await cache.modules()
    #expect(kept.count == HSRPluginModuleCache.maximumModules)
    #expect(kept[HSRPluginModuleKey(file: URL(filePath: "/apps/0.hsr"), component: .plugin)] == nil)
  }
}
