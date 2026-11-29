import Foundation
import HarmonyHSR
import Testing

/// How a script's run ends when its own code fails or is stopped.
@Suite("HSR script failures")
struct HSRScriptFailureTests {
  @Test("an uncaught error keeps everything the script printed")
  func uncaughtErrorKeepsOutput() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-failure-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let script = """
      print("marker before the failure")
      _ = try HSR.files.search("needle").in("missing-folder").run()
      """
    let timeout: Int64 = 600
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: timeout)
    let module = try HSRWasmModule(bytes: bytes)
    let fuel = min(UInt64(timeout) * HSRWasmModule.fuelPerSecond, HSRWasmModule.defaultFuel)
    do {
      _ = try await module.runWASI(in: folder, fuel: fuel)
      Issue.record("the script should have failed")
    } catch let error as HSRWasmError {
      let text = error.errorDescription ?? "\(error)"
      #expect(text.contains("marker before the failure"), "\(text)")
      #expect(text.contains("missing-folder"), "\(text)")
    }
  }
}
