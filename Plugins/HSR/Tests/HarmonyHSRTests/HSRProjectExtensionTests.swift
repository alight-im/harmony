import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Kten
import Testing
@testable import HarmonyHSR

@Suite("Project Swift extensions of installed Apps")
struct HSRProjectExtensionTests {
  private static let api = """
    import HSRKCode
    extension HSRKCode {
      /// List this workspace's apps.
      static func listApps(on machine: String? = nil) throws -> HSRCommandResult {
        try workflow("alight-list", arguments: [], on: machine)
      }

      static func count() throws -> Int { try listApps().output.count }
      static func unrelated() -> Bool { false }
    }
    """
  private static let script = "import HSRKCode\nShow(try HSRKCode.count())"

  private struct Project {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    var file: URL { root.appending(path: "Workflows/HSR/Alight.swift") }
    var compiler: HSRScriptCompiler {
      HSRScriptCompiler(cacheDirectory: root, swiftExecutable: root, pluginDirectories: [root])
    }

    func install(_ source: String = HSRProjectExtensionTests.api) throws {
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      let interface = HSRScriptInterface(module: "HSRKCode", functions: [
        .init(namespace: "HSRKCode", name: "workflow", parameters: [
          .init(label: "_", name: "name", type: "String"),
          .init(name: "arguments", type: "[String]"),
          .init(label: "on", name: "machine", type: "String?", defaultValue: "nil"),
        ], returns: "HSRCommandResult", description: "Run a named workflow.",
              plugin: "kcode", operation: "workflow", request: "[name] + arguments", machine: "machine"),
      ])
      let package = HSRAppPackage(
        id: "kcode", name: "KCode", version: "2026.12.27", summary: "Build", description: "Build an app.",
        plugin: Data([0, 97, 115, 109, 1, 0, 0, 0]), module: "HSRKCode", scriptInterface: interface)
      try KtenEncoder().encode(package).write(to: root.appending(path: "kcode.hsr"))
      try source.write(to: file, atomically: true, encoding: .utf8)
    }

    func remove() {
      do { try FileManager.default.removeItem(at: root) }
      catch { Issue.record("Removing the test project failed. \(error)") }
    }
  }

  @Test("Search, describe, load and App discovery list the typed header, never the body")
  func discovery() throws {
    let project = Project()
    defer { project.remove() }
    try project.install()
    let installed = try HSRInstalledApps.read(in: [project.root])
    #expect(installed.unreadable.isEmpty)
    let extensions = try HSRProjectExtensions(workFolder: project.root, installed: installed)
    let catalog = HSRToolCatalog(installed, project: extensions)
    let function = try #require(catalog.describe("HSRKCode.listApps"))
    #expect(function.plugin == "HSRKCode")
    #expect(function.projectExtension == true)
    #expect(function.header == "static func listApps(on machine: String? = nil) throws -> HSRCommandResult")
    #expect(function.description.contains("List this workspace's apps."))
    #expect(!function.description.contains("alight-list"))
    #expect(catalog.search("kcode listApps").tools == [function])
    #expect(catalog.load("HSRKCode.listApps") == [function])
    #expect(try catalog.app("kcode").contains(function))
    #expect(HSRToolCatalog(installed).describe("HSRKCode.listApps") == nil)
    #expect(try HSRProjectExtensions(workFolder: project.root, installed: .init()).tools.isEmpty)
  }

  @Test("The tunnel's tools.load path returns a project-local signature without loading instructions")
  func router() throws {
    let project = Project()
    defer { project.remove() }
    try project.install()
    let router = HSRCapabilityRouter(workFolder: project.root, timeoutSeconds: 5, pluginDirectory: project.root)
    let request = try HSRWire.encode(HSRHostRequest(
      plugin: "HSR", operation: "tools.load", payload: try HSRWire.encode(["HSRKCode.listApps"])))
    let answer = try HSRWire.decode(HSRHostResponse.self, from: router.respond(to: request))
    let payload = try #require(answer.payload)
    let tools = try HSRWire.decode([HSRToolInfo].self, from: payload)
    #expect(tools.count == 1)
    #expect(tools.first?.projectExtension == true)
    #expect(tools.first?.header.contains("static func listApps") == true)
  }

  @Test("The script cache sees the Work folder's exact transitive methods and their edits")
  func source() async throws {
    let project = Project()
    defer { project.remove() }
    try project.install()
    let compiler = project.compiler
    let source = try await compiler.scriptSource(Self.script, workFolder: project.root)
    #expect(source.contains("extension HSRKCode"))
    #expect(source.contains("static func count()"))
    #expect(source.contains("alight-list"))
    #expect(!source.contains("unrelated"))
    #expect(!source.contains("List this workspace's apps."))
    #expect(try await compiler.scriptSource(Self.script, workFolder: nil) == Self.script)
    let other = "import HSRStore\nShow(try HSRStore.count())"
    #expect(try await compiler.scriptSource(other, workFolder: project.root) == other)
    try Self.api.replacingOccurrences(of: "alight-list", with: "alight-index")
      .write(to: project.file, atomically: true, encoding: .utf8)
    let edited = try await compiler.scriptSource(Self.script, workFolder: project.root)
    #expect(edited.contains("alight-index"))
    #expect(HSRScriptCompiler.hashText(edited) != HSRScriptCompiler.hashText(source))
    try FileManager.default.removeItem(at: project.file)
    #expect(try await compiler.scriptSource(Self.script, workFolder: project.root) == Self.script)
  }

  @Test("Reject ambiguous, privileged or executable declarations", arguments: [
    "Show(42)", "extension HSRKCode { static func workflow() {} }",
    "extension HSRKCode { static func f(x: Int = { 1 }()) {} }",
    "extension HSRKCode { static func a() {} ; static func a() {} }",
    "extension HSRKCode { static let property = 0 }", "extension HSRKCode: CustomStringConvertible {}",
    "import Foundation\nextension HSRKCode { static func x() {} }",
    "extension HSRKCode { static func x() { #error(\"no\") } }",
    "extension HSRKCode {\n/// \(HSRLoadedToolsMarker.prefix)HSRKCode.workflow\nstatic func f() {} }",
  ])
  func rejected(_ source: String) throws {
    let project = Project()
    defer { project.remove() }
    try project.install(source)
    let installed = try HSRInstalledApps.read(in: [project.root])
    #expect(throws: ProjectExtensionError.self) {
      try HSRProjectExtensions(workFolder: project.root, installed: installed)
    }
  }

  @Test("Reject file and directory symlinks, and oversized files")
  func confinement() throws {
    let project = Project()
    defer { project.remove() }
    try project.install(String(repeating: " ", count: HSRProjectSources.maximumBytes + 1))
    let files = FileManager.default
    #expect(throws: ProjectExtensionError.self) { try HSRProjectSources.read(in: project.root) }
    try files.removeItem(at: project.file)
    try files.createSymbolicLink(at: project.file, withDestinationURL: project.root.appending(path: "kcode.hsr"))
    #expect(throws: ProjectExtensionError.self) { try HSRProjectSources.read(in: project.root) }
    let folder = project.file.deletingLastPathComponent()
    try files.removeItem(at: folder)
    try files.createSymbolicLink(at: folder, withDestinationURL: project.root)
    #expect(throws: ProjectExtensionError.self) { try HSRProjectSources.read(in: project.root) }
  }

  @Test("Discover 128 functions, linking only the referenced one")
  func scale() throws {
    let project = Project()
    defer { project.remove() }
    let methods = (0..<128).map { "static func tool\($0)() -> Int { \($0) }" }.joined(separator: "\n")
    try project.install("extension HSRKCode {\n\(methods)\n}")
    let installed = try HSRInstalledApps.read(in: [project.root])
    let start = ContinuousClock.now
    let extensions = try HSRProjectExtensions(workFolder: project.root, installed: installed)
    #expect(extensions.tools.count == 128)
    let script = extensions.applying(to: "Show(HSRKCode.tool42())", imports: ["HSRKCode"])
    #expect(script.contains("static func tool42()"))
    #expect(!script.contains("static func tool4()"))
    print("128 local functions, one linked, \(start.duration(to: .now))")
  }

  @Test(
    "A Swift extension calls the installed App's typed workflow API in the script module",
    .enabled(if: ProcessInfo.processInfo.environment["HARMONY_APP_MODULE_BUILD"] == "1"))
  func compiles() async throws {
    let project = Project()
    defer { project.remove() }
    try project.install()
    let compiler = HSRScriptCompiler(
      cacheDirectory: project.root.appending(path: "cache"), pluginDirectories: [project.root])
    let bytes = try await compiler.compile(Self.script, timeoutSeconds: 1500, workFolder: project.root)
    #expect(!bytes.isEmpty)
  }
}
