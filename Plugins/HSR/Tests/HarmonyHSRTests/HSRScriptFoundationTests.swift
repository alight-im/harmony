import Foundation
import HarmonyHSR
import Testing

/// A Work script keeps all of Foundation without ICU's locale data
/// (HSRScriptCompiler, HSRICUData).
@Suite("HSR scripts and Foundation")
struct HSRScriptFoundationTests {
  @Test("a script imports Foundation, runs, and its module carries no ICU data")
  func importsFoundation() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-foundation-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let script = """
      import Foundation
      struct Point: Codable { var x: Int; var y: Int }
      let data = try JSONEncoder().encode(Point(x: 1, y: 2))
      print(String(decoding: data, as: UTF8.self))
      print(Date(timeIntervalSince1970: 0).timeIntervalSince1970)
      """
    let timeout: Int64 = 600
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: timeout)
    // ICU's data alone is 34 MB.
    #expect(bytes.count < 30_000_000, "module is \(bytes.count) bytes")
    let module = try HSRWasmModule(bytes: bytes)
    let fuel = min(UInt64(timeout) * HSRWasmModule.fuelPerSecond, HSRWasmModule.defaultFuel)
    let output = try await module.runWASI(in: folder, fuel: fuel)
    #expect(output.contains("\"x\":1"), "\(output)")
    #expect(output.contains("0.0"), "\(output)")
  }
}
