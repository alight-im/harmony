import Foundation
import HSRAppPackage
import Kten
import Testing

@testable import HarmonyHSR

/// Reading the installed Apps: one that cannot be read is named and left
/// out, and every script still has the others (PLUGIN_ARCHITECTURE.md,
/// Script interfaces).
@Suite("Installed Apps")
struct HSRInstalledAppsTests {
  /// A folder with `store`, `cloud`, whose function takes three options as
  /// Apps packaged before that rule may, and `broken`, which is no package.
  static func withApps(_ body: (URL) async throws -> Void) async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-installed-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    for (id, options) in [("store", 1), ("cloud", 3)] {
      let module = "HSR\(id.capitalized)"
      let package = HSRAppPackage(
        id: id, name: id, version: "1.0.0", summary: "", description: "", plugin: Data([0]), module: module,
        scriptInterface: HSRScriptInterface(
          module: module,
          functions: [
            .init(
              namespace: module, name: "list",
              parameters: (0..<options).map { .init(name: "option\($0)", type: "Int", defaultValue: "0") },
              returns: nil, description: "Lists.", plugin: id, operation: "list", request: "option0")
          ]))
      try KtenEncoder().encode(package).write(to: folder.appending(path: "\(id).hsr"))
    }
    try Data("not a package".utf8).write(to: folder.appending(path: "broken.hsr"))
    try await body(folder)
  }

  @Test("an App that cannot be read is named and takes no other away")
  func namesUnreadable() async throws {
    try await Self.withApps { folder in
      let reading = try HSRInstalledApps.read(in: [folder])
      #expect(reading.interfaces.map(\.app) == ["cloud", "store"])
      #expect(reading.unreadable.map(\.file) == ["broken.hsr"])
    }
  }

  @Test("scripts import the readable Apps, and a missing module's error names the unreadable one")
  func scriptsKeepWorking() async throws {
    try await Self.withApps { folder in
      let compiler = HSRScriptCompiler(cacheDirectory: folder.appending(path: "cache"), pluginDirectories: [folder])
      for _ in 0..<2 {  // Read, then kept.
        let modules = try await compiler.appModules(importedBy: "import HSRStore\nimport HSRCloud\n")
        #expect(modules.map(\.moduleName) == ["HSRCloud", "HSRStore"])
      }
      let missing = try await compiler.explained("error: no such module 'HSRBroken'")
      #expect(missing.contains("The installed App broken.hsr could not be read"))
      #expect(try await compiler.explained("error: cannot find 'x'") == "error: cannot find 'x'")
      try FileManager.default.removeItem(at: folder.appending(path: "broken.hsr"))
      #expect(try await compiler.installedApps().unreadable.isEmpty)
    }
  }

  @Test("asking for an unreadable App says why, not that it is missing")
  func discoveryExplains() async throws {
    try await Self.withApps { folder in
      let catalog = HSRToolCatalog(try HSRInstalledApps.read(in: [folder]))
      #expect(try catalog.app("store").count == 1)
      #expect(throws: HSRInstalledAppsError.self) { try catalog.app("broken") }
      #expect(throws: HSRCapabilityError.self) { try catalog.app("absent") }
    }
  }
}
