import Foundation
import HSRAppPackage
import Kten
import Testing
@testable import HarmonyHSR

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

  @Test("an import that ends with a semicolon names its module without it")
  func importBeforeSemicolon() {
    #expect(HSRScriptCompiler.importedModules("import HSRKCode; Show(1); import struct HSRSwift.Foo") == ["HSRKCode", "HSRSwift"])
  }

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

  @Test("a group module keeps only referenced functions and their transitive types")
  func selectedFunctions() {
    let interface = HSRScriptInterface(
      module: "HSRStore",
      groups: [.init(name: "Buckets", summary: "Buckets.")],
      functions: [
        .init(
          namespace: "Buckets", name: "list", group: "Buckets", parameters: [],
          returns: "Buckets.Page", description: "Lists buckets.", plugin: "store", operation: "list",
          request: "Buckets.ListInput()"),
        .init(
          namespace: "Buckets", name: "delete", group: "Buckets", parameters: [],
          returns: "Buckets.Deleted", description: "Deletes a bucket.", plugin: "store", operation: "delete",
          request: "Buckets.DeleteInput()"),
      ],
      types: [
        .init(name: "Buckets.ListInput", group: "Buckets", kind: .structure([])),
        .init(name: "Buckets.Page", group: "Buckets", kind: .structure([
          .init(name: "items", type: "[Buckets.Bucket]"),
        ])),
        .init(name: "Buckets.Bucket", group: "Buckets", kind: .structure([
          .init(name: "name", type: "String"),
        ])),
        .init(name: "Buckets.DeleteInput", group: "Buckets", kind: .structure([])),
        .init(name: "Buckets.Deleted", group: "Buckets", kind: .structure([])),
      ])
    let uses = HSRScriptModuleSource.identifiers(in: "let page = try Buckets.list()")
    let text = HSRScriptModuleSource(interface: interface, group: "Buckets", uses: uses).source
    #expect(text.contains("public static func list("))
    #expect(text.contains("public struct ListInput:"))
    #expect(text.contains("public struct Page:"))
    #expect(text.contains("public struct Bucket:"))
    #expect(!text.contains("public static func delete("))
    #expect(!text.contains("public struct DeleteInput:"))
    #expect(!text.contains("public struct Deleted:"))
  }

  @Test("nested types with matching names retain the required dependency")
  func selectedNestedTypes() {
    let interface = HSRScriptInterface(
      module: "HSRStore", groups: [.init(name: "Buckets", summary: "Buckets.")], functions: [],
      types: [
        .init(name: "Buckets.First", group: "Buckets", kind: .structure([])),
        .init(name: "Buckets.First.Result", group: "Buckets", kind: .structure([])),
        .init(name: "Buckets.Second", group: "Buckets", kind: .structure([])),
        .init(name: "Buckets.Second.Result", group: "Buckets", kind: .structure([])),
      ])
    func selected(returning type: String) -> Set<String> {
      let function = HSRScriptInterface.Function(
        namespace: "Buckets", name: "list", group: "Buckets", parameters: [], returns: type,
        description: "Lists.", plugin: "store", operation: "list", request: "Empty()")
      return Set(interface.types(in: "Buckets", for: [function], naming: []).map(\.name))
    }
    #expect(selected(returning: "Second.Result") == ["Buckets.Second", "Buckets.Second.Result"])
    #expect(selected(returning: "Result") == [
      "Buckets.First", "Buckets.First.Result", "Buckets.Second", "Buckets.Second.Result",
    ])
  }

  @Test("the compiler selects the functions used by an installed group")
  func compilerSelectsFunctions() async throws {
    let root = URL.temporaryDirectory.appending(path: "hsr-selection-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let interface = HSRScriptInterface(
      module: "HSRStore", groups: [.init(name: "Buckets", summary: "Buckets.")],
      functions: [
        .init(namespace: "Buckets", name: "list", group: "Buckets", parameters: [], returns: nil,
          description: "Lists.", plugin: "store", operation: "list", request: "Empty()"),
        .init(namespace: "Buckets", name: "delete", group: "Buckets", parameters: [], returns: nil,
          description: "Deletes.", plugin: "store", operation: "delete", request: "Empty()"),
      ])
    let package = HSRAppPackage(
      id: "store", name: "Store", version: "26.11.5", summary: "A store", description: "A store.",
      plugin: Data([0, 97, 115, 109, 1, 0, 0, 0]), module: "HSRStore", scriptInterface: interface)
    try KtenEncoder().encode(package).write(to: root.appending(path: "store.hsr"))
    let compiler = HSRScriptCompiler(cacheDirectory: root, swiftExecutable: root, pluginDirectories: [root])
    let modules = try await compiler.appModules(importedBy: "import HSRStoreBuckets\ntry Buckets.list()")
    let group = try #require(modules.first { $0.moduleName == "HSRStoreBuckets" })
    #expect(group.source.contains("public static func list("))
    #expect(!group.source.contains("public static func delete("))
    try FileManager.default.removeItem(at: root)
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
      Show([input.prefix ?? "", StoreKind.hot.rawValue, Buckets.Kind.cold.rawValue])
      """, timeoutSeconds: 1500)
    #expect(!bytes.isEmpty)
  }

  /// A packaged App's modules, named by `HARMONY_APP_MODULE_PACKAGE` (a
  /// `.hsr`, or a folder of them) and `HARMONY_APP_MODULE_IMPORTS` (modules, comma-separated),
  /// written and compiled as a computer would before the App is published.
  /// `HARMONY_APP_MODULE_SOURCE` may name calls the compiled script uses.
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
    let body = environment["HARMONY_APP_MODULE_SOURCE"] ?? #"Show("compiled")"#
    let source = imports.map { "import \($0)" }.joined(separator: "\n") + "\n" + body + "\n"
    let clock = ContinuousClock()
    let start = clock.now
    let bytes = try await compiler.compile(source, timeoutSeconds: 1500)
    print("packaged modules \(imports) compiled and linked in \(start.duration(to: clock.now)), \(bytes.count) bytes")
    #expect(!bytes.isEmpty)
  }
}

/// A request type's module source (PLUGIN_ARCHITECTURE.md, Order-free
/// calls): `init()`, defaulted `var`s and one modifier per field.
@Suite("App script module requests")
struct HSRAppScriptModuleRequestTests {
  @Test("a request gets init(), a modifier per field and no memberwise initializer")
  func requestSource() throws {
    let interface = HSRScriptInterface(
      module: "HSRBuild",
      functions: [
        .init(
          namespace: "HSRBuild", name: "build",
          parameters: [
            .init(label: "_", name: "request", type: "HSRBuild.Build", defaultValue: "HSRBuild.Build()"),
            .init(label: "on", name: "machine", type: "String?", defaultValue: "nil"),
          ],
          returns: "HSRCommandResult", description: "Builds.", plugin: "build-tools", operation: "build",
          request: "request", machine: "machine"),
      ],
      types: [
        .init(name: "HSRBuild.Toolchain", kind: .union([.init(name: "swiftly", type: "String", defaultValue: "\"\"")])),
        .init(name: "HSRBuild.Build", kind: .request([
          .init(name: "package", type: "String", defaultValue: "\".\""),
          .init(name: "toolchain", type: "HSRBuild.Toolchain?", key: "compiler", defaultValue: "nil"),
        ])),
      ])
    try HSRScriptInterfaceRules.validate(interface)
    let text = HSRScriptModuleSource(interface: interface).source
    #expect(text.contains("public struct Build: HSRRequest {"))
    #expect(text.contains(#"public var package: String = ".""#))
    #expect(text.contains("public init() {}"))
    #expect(!text.contains("public init(package:"))
    #expect(text.contains("public func toolchain(_ value: HSRBuild.Toolchain) -> Self {"))
    #expect(text.contains("public func package(_ value: String) -> Self {"))
    #expect(text.contains(#"case toolchain = "compiler""#))
    #expect(text.contains(#"case swiftly(String = "")"#))
    #expect(text.contains("public static func build(_ request: HSRBuild.Build = HSRBuild.Build(), on machine: String? = nil)"))
  }
}
