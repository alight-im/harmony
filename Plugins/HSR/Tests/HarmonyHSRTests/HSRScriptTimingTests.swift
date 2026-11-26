import Foundation
import HarmonyHSR
import Testing

/// How long a script's run takes once its module is cached: the compile is
/// a cache read, so what remains is module load, instantiation and the host
/// call (issue 2's warm-cache budget).
@Suite("HSR script timing")
struct HSRScriptTimingTests {
  @Test("a cached trivial script runs in a few seconds")
  func warmRunIsFast() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-timing-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    try "x".write(
      to: folder.appending(path: "warm-marker.txt"), atomically: true, encoding: .utf8)
    let script = "print(try HSR.files.list())\n"
    let clock = ContinuousClock()

    // The first compile fills the module cache; its cost is the cold path.
    let coldStart = clock.now
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: 600)
    let cold = coldStart.duration(to: clock.now)

    let warmStart = clock.now
    let module = try HSRWasmModule(bytes: bytes)
    let output = try await module.runWASI(in: folder, fuel: HSRWasmModule.defaultFuel)
    let warm = warmStart.duration(to: clock.now)

    #expect(output.contains("warm-marker.txt"), "the script's printout: \(output)")
    // A warm run is bounded by module load and execution — the compiler is
    // a cache read. The bound is generous; the target is a few seconds.
    #expect(warm < .seconds(15), "cold compile \(cold), warm run \(warm)")
  }
}
