import Foundation
import HarmonyHSR
import Testing

/// What makes a repeated script fast: its module comes from the cache, so a
/// run needs no compiler (PLUGIN_ARCHITECTURE.md, Loading modules).
@Suite("HSR script cache")
struct HSRScriptCacheTests {
  @Test("a script built before runs again without the compiler")
  func aCachedScriptNeedsNoCompiler() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-cache-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    try "x".write(
      to: folder.appending(path: "warm-marker.txt"), atomically: true, encoding: .utf8)
    let script = "Show(try HSR.files.list())\n"
    let built = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: 600)

    // A compiler that has no Swift to run: only the cache can answer.
    let withoutSwift = HSRScriptCompiler(swiftExecutable: folder.appending(path: "no-swift-here"))
    let cached = try await withoutSwift.compile(script, timeoutSeconds: 600)
    #expect(cached == built)
    let output = try await HSRWasmModule(bytes: cached).runWASI(in: folder, fuel: HSRWasmModule.defaultFuel)
    #expect(output.contains("warm-marker.txt"), "what the script showed: \(output)")
  }

  /// The tunnel and its `--prepare-scripts` are two programs with one folder.
  @Test("two compilers sharing a folder each get their own script's module")
  func compilersShareAFolder() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-shared-\(UUID().uuidString)", directoryHint: .isDirectory)
    let work = folder.appending(path: "work", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let answers = try await withThrowingTaskGroup(of: (Int, String).self) { group in
      for number in 1...3 {
        group.addTask {
          let compiler = HSRScriptCompiler(cacheDirectory: folder.appending(path: "cache"))
          let bytes = try await compiler.compile("Show(\"script \(number)\")\n", timeoutSeconds: 1500)
          return (number, try await HSRWasmModule(bytes: bytes).runWASI(in: work))
        }
      }
      return try await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
    }
    for number in 1...3 {
      let own = try #require(answers[number])
      #expect((1...3).filter { own.contains("script \($0)") } == [number], "script \(number) showed: \(own)")
    }
  }
}
