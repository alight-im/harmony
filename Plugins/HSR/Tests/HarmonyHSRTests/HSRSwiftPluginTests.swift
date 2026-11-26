import Foundation
import HarmonyHSR
import Testing

/// HSRSwift as a Work script uses it: the script imports the plugin and the
/// host runs SwiftPM on a package in the Work folder (PLUGIN_ARCHITECTURE.md,
/// Built-in plugins).
@Suite("HSRSwift plugin")
struct HSRSwiftPluginTests {
  @Test("a script builds a package in its Work folder")
  func buildsAPackage() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-swift-\(UUID().uuidString)", directoryHint: .isDirectory)
    let sources = folder.appending(path: "Sources/Greeting", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    try """
      // swift-tools-version: 6.0
      import PackageDescription
      let package = Package(name: "Greeting", targets: [.target(name: "Greeting")])
      """.write(to: folder.appending(path: "Package.swift"), atomically: true, encoding: .utf8)
    try "public let greeting = \"hello\"\n".write(
      to: sources.appending(path: "Greeting.swift"), atomically: true, encoding: .utf8)

    let script = """
      import HSRSwift
      let result = try HSRSwift.build()
      print("exit \\(result.exitCode)")
      print(result.output)
      """
    let timeout: Int64 = 600
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: timeout)
    let module = try HSRWasmModule(bytes: bytes)
    let fuel = min(UInt64(timeout) * HSRWasmModule.fuelPerSecond, HSRWasmModule.defaultFuel)
    let output = try await module.runWASI(in: folder, fuel: fuel)
    #expect(output.contains("exit 0"), "\(output)")
    #expect(output.contains("Build complete"), "\(output)")
  }
}
