import Foundation
import HarmonyHSR
import Testing

/// Tool discovery as a Work script uses it: compiled like a Work call and run
/// in the WASI runtime with the same fuel (PLUGIN_ARCHITECTURE.md, Tool
/// discovery).
@Suite("HSR tool discovery")
struct HSRToolDiscoveryTests {
  @Test("loading a function prints its marker and header")
  func loadsAFunction() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-tool-discovery-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let timeout: Int64 = 600
    let bytes = try await HSRScriptCompiler.shared.compile(#"HSR.loadTools(["HSR.files.read"])"#, timeoutSeconds: timeout)
    let module = try HSRWasmModule(bytes: bytes)
    let fuel = min(UInt64(timeout) * HSRWasmModule.fuelPerSecond, HSRWasmModule.defaultFuel)
    let output = try await module.runWASI(in: folder, fuel: fuel)
    #expect(output.contains(HSRLoadedToolsMarker.prefix + "HSR.files.read"))
    #expect(output.contains("Loaded HSR.files.read:"))
  }
}
