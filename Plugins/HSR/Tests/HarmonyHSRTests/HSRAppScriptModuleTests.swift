import Foundation
import HSRAppPackage
import HarmonyHSR
import Kten
import Testing

/// App script modules written from interfaces (PLUGIN_ARCHITECTURE.md,
/// Script interfaces): the source Harmony writes, and, opt-in, a script
/// importing an installed App's module and one of its groups compiled end to end.
@Suite("App script modules")
struct HSRAppScriptModuleTests {
  static let interface = HSRScriptInterface(
    module: "HSRStore",
    groups: [.init(name: "Buckets", summary: "Buckets and what they hold.")],
    functions: [
      .init(
        namespace: "HSRStore", name: "status", parameters: [
          .init(name: "page", type: "Int", defaultValue: "1"), .init(label: "on", name: "machine", type: "String?", defaultValue: "nil"),
        ], returns: "HSRCommandResult", description: "The store's state.", plugin: "store", operation: "status",
        request: "HSRPackageRequest(page: page)", machine: "machine"),
      .init(
        namespace: "Buckets", name: "list", group: "Buckets", parameters: [.init(name: "prefix", type: "String?", defaultValue: "nil")],
        returns: "[Buckets.Bucket]", description: "Every bucket.", plugin: "store", operation: "buckets list",
        request: "Buckets.ListInput(prefix: prefix, kind: .cold)"),
    ],
    types: [
      .init(name: "StoreKind", kind: .enumeration(rawType: "String", cases: [.init(name: "hot", rawValue: "\"HOT\"")])),
      .init(name: "Buckets.ListInput", group: "Buckets", kind: .structure([
        .init(name: "prefix", type: "String?", key: "Prefix"), .init(name: "kind", type: "Buckets.Kind?", key: "Kind"),
      ])),
      .init(name: "Buckets.Kind", group: "Buckets", kind: .stringValue([.init(name: "cold", rawValue: "\"COLD\"")])),
      .init(name: "Buckets.Bucket", group: "Buckets", kind: .structure([.init(name: "name", type: "String")]), conformances: ["Equatable"]),
    ])

  @Test("an App's module and a group's module are thin clients of its plugin")
  func source() throws {
    try HSRScriptInterfaceRules.validate(Self.interface)
    let app = HSRScriptModuleSource(interface: Self.interface).source
    #expect(app.contains("public enum HSRStore {}"))
    #expect(app.contains(#"try HSRRemoteCall.call(plugin: "store", operation: "status", request: HSRPackageRequest(page: page), on: machine, as: HSRCommandResult.self)"#))
    #expect(app.contains("public enum StoreKind: String, Codable, Sendable {"))
    #expect(!app.contains("Buckets"))
    let group = HSRScriptModuleSource(interface: Self.interface, group: "Buckets")
    #expect(group.moduleName == "HSRStoreBuckets")
    #expect(group.dependencies == ["HSRStore"])
    let text = group.source
    #expect(text.contains("@_exported import HSRStore"))
    #expect(text.contains("public enum Buckets: HSRToolGroup {}"))
    #expect(text.contains(#"case prefix = "Prefix""#))
    #expect(text.contains("public init(prefix: String? = nil, kind: Buckets.Kind? = nil)"))
    #expect(text.contains(#"public static let cold = Self(rawValue: "COLD")"#))
    #expect(text.contains("public struct Bucket: Codable, Sendable, Equatable {"))
  }

  @Test(
    "a script importing an installed App's group compiles against modules written on this computer",
    .enabled(if: ProcessInfo.processInfo.environment["HARMONY_APP_MODULE_BUILD"] == "1"))
  func compiles() async throws {
    let root = URL.temporaryDirectory.appending(path: "hsr-app-modules-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: root) } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    let plugins = root.appending(path: "plugins", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: plugins, withIntermediateDirectories: true)
    let package = HSRAppPackage(
      id: "store", name: "Store", version: "26.11.5", summary: "A store", description: "A store.",
      plugin: Data([0, 97, 115, 109, 1, 0, 0, 0]), module: "HSRStore", scriptInterface: Self.interface)
    try KtenEncoder().encode(package).write(to: plugins.appending(path: "store.hsr"))
    let compiler = HSRScriptCompiler(cacheDirectory: root.appending(path: "cache"), pluginDirectories: [plugins])
    let bytes = try await compiler.compile("""
      import HSRStoreBuckets
      let input = Buckets.ListInput(prefix: "logs/")
      print(input.prefix ?? "", StoreKind.hot.rawValue, Buckets.Kind.cold.rawValue)
      """, timeoutSeconds: 1500)
    #expect(!bytes.isEmpty)
  }

  /// A packaged App's modules, named by `HARMONY_APP_MODULE_PACKAGE` (a
  /// `.hsr`, or a folder of them) and `HARMONY_APP_MODULE_IMPORTS` (modules, comma-separated),
  /// written and compiled as a computer would before the App is published.
  @Test(
    "a packaged App's modules compile",
    .enabled(if: ProcessInfo.processInfo.environment["HARMONY_APP_MODULE_PACKAGE"] != nil))
  func packagedModulesCompile() async throws {
    let environment = ProcessInfo.processInfo.environment
    let package = URL(filePath: try #require(environment["HARMONY_APP_MODULE_PACKAGE"]))
    let imports = (environment["HARMONY_APP_MODULE_IMPORTS"] ?? "").split(separator: ",").map(String.init)
    let root = URL.temporaryDirectory.appending(path: "hsr-packaged-modules-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: root) } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    // A folder of packages is used as it is; one package is copied into one.
    var plugins = root.appending(path: "plugins", directoryHint: .isDirectory)
    if package.pathExtension == HSRAppPackage.fileExtension {
      try FileManager.default.createDirectory(at: plugins, withIntermediateDirectories: true)
      try FileManager.default.copyItem(at: package, to: plugins.appending(path: package.lastPathComponent))
    } else {
      plugins = package
    }
    let compiler = HSRScriptCompiler(cacheDirectory: root.appending(path: "cache"), pluginDirectories: [plugins])
    let source = imports.map { "import \($0)" }.joined(separator: "\n") + "\nprint(\"compiled\")\n"
    let clock = ContinuousClock()
    let start = clock.now
    let bytes = try await compiler.compile(source, timeoutSeconds: 1500)
    print("packaged modules \(imports) compiled and linked in \(start.duration(to: clock.now)), \(bytes.count) bytes")
    #expect(!bytes.isEmpty)
  }
}
