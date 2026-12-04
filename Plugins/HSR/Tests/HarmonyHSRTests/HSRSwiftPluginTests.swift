import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import HarmonyHSR
import Kten
import Testing

/// Both halves of the Swift Tools App (PLUGIN_ARCHITECTURE.md, Harmony's
/// Apps): what a script imports, and what its plugin runs.
@Suite("Swift Tools App")
struct HSRSwiftPluginTests {
  @Test("a script compiles against the interface the App ships")
  func aScriptImportsTheApp() async throws {
    try await withFolder { folder in
      let sdk = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR/HSRSwift", directoryHint: .isDirectory)
      let sources = try FileManager.default.contentsOfDirectory(at: sdk, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "swift" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        .map { (path: $0.path(percentEncoded: false), text: try String(contentsOf: $0, encoding: .utf8)) }
      let interface = try ScriptInterfaceExtractor(app: "swift-tools", module: "HSRSwift").extract(sources: sources).interface
      let package = HSRAppPackage(
        id: "swift-tools", name: "Swift Tools", version: "1.0.0", summary: "Build Swift packages",
        description: "Builds, runs and tests.", plugin: Data([0, 97, 115, 109, 1, 0, 0, 0]), module: "HSRSwift",
        scriptInterface: interface)
      try KtenEncoder().encode(package).write(to: folder.appending(path: "swift-tools.hsr"))
      let bytes = try await HSRScriptCompiler(pluginDirectories: [folder]).compile(
        """
        import HSRSwift
        let result = try HSRSwift.build(HSRSwift.Build().product("Greeting"))
        print("exit \\(result.exitCode)")
        """, timeoutSeconds: 1500)
      #expect(!bytes.isEmpty)
    }
  }

  @Test("the App's build operation builds a package in the Work folder")
  func theAppBuildsAPackage() async throws {
    try await withFolder { folder in
      let sources = folder.appending(path: "Sources/Greeting", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
      try """
        // swift-tools-version: 6.0
        import PackageDescription
        let package = Package(name: "Greeting", targets: [.target(name: "Greeting")])
        """.write(to: folder.appending(path: "Package.swift"), atomically: true, encoding: .utf8)
      try "public let greeting = \"hello\"\n".write(
        to: sources.appending(path: "Greeting.swift"), atomically: true, encoding: .utf8)

      let operations = HSRSwiftToolsOperations { command, directory in
        try Self.run(command, in: folder.appending(path: directory, directoryHint: .isDirectory))
      }
      let answer = try operations.handle("build", payload: HSRWire.encode(HSRSwift.Build()))
      let result = try HSRWire.decode(HSRCommandResult.self, from: answer)
      #expect(result.exitCode == 0, "\(result.output)")
      #expect(result.output.contains("Build complete"), "\(result.output)")
    }
  }

  private static func run(_ command: HSRSwiftToolchains.Command, in directory: URL) throws -> HSRCommandResult {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/env")
    process.arguments = [command.executable] + command.arguments
    process.currentDirectoryURL = directory
    process.environment = ProcessInfo.processInfo.environment.merging(command.environment) { _, added in added }
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return HSRCommandResult(exitCode: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
  }

  private func withFolder(_ body: (URL) async throws -> Void) async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-swift-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    try await body(folder)
  }
}
