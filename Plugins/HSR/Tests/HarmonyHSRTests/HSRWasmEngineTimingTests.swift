import Foundation
import HarmonyHSR
import Testing

/// What each engine takes for the same script modules: compiling (Wasmtime)
/// or parsing (WasmKit) the module, then instantiating and running it, for
/// a trivial script and a CPU-heavy one (PLUGIN_ARCHITECTURE.md, Script
/// speed). The times are printed; the checks are that both engines give the
/// same output.
@Suite("HSR engine timing")
struct HSRWasmEngineTimingTests {
  /// Builds, hashes, sorts and counts 20,000 strings: a loop over thousands
  /// of file names, with no host call.
  static let cpuHeavyScript = """
    var words: [String] = []
    for index in 0..<20_000 { words.append("file-\\(index % 977)-\\(index).swift") }
    var counts: [String: Int] = [:]
    var checksum: UInt64 = 0
    for word in words {
      let stem = word.split(separator: "-")[1]
      counts[String(stem), default: 0] += 1
      for byte in word.utf8 { checksum = checksum &* 31 &+ UInt64(byte) }
    }
    let sorted = words.sorted()
    print("words \\(words.count) stems \\(counts.count) first \\(sorted[0]) checksum \\(checksum)")
    """

  @Test("both engines run the same scripts and print the same output")
  func compareEngines() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-engine-timing-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let scripts = [("trivial", "print(\"hello\")\n"), ("cpu-heavy", Self.cpuHeavyScript)]
    let clock = ContinuousClock()
    for (name, source) in scripts {
      let compileStart = clock.now
      let bytes = try await HSRScriptCompiler.shared.compile(source, timeoutSeconds: 600)
      print("timing \(name): swiftc or module cache \(compileStart.duration(to: clock.now)), \(bytes.count) bytes")
      var outputs: [String] = []
      for engine in HSRWasmEngine.available {
        let loadStart = clock.now
        let module = try HSRWasmModule(bytes: bytes, engine: engine)
        let loaded = clock.now
        let output = try await module.runWASI(in: folder, fuel: engine.maximumFuel)
        let ran = clock.now
        print(
          "timing \(name) \(module.compiler): load \(loadStart.duration(to: loaded)), "
            + "instantiate and run \(loaded.duration(to: ran))")
        outputs.append(output)
      }
      if HSRWasmEngine.preferred.description == "Wasmtime" {
        outputs.append(try await Self.runOptimized(name, bytes: bytes, in: folder))
      }
      #expect(Set(outputs).count == 1, "\(name) printed \(outputs)")
    }
  }

  /// Loads the module again until Cranelift's background build is on disk
  /// (at most four minutes), then times loading and running that build.
  private static func runOptimized(_ name: String, bytes: Data, in folder: URL) async throws -> String {
    let clock = ContinuousClock()
    let waited = clock.now
    while true {
      let loadStart = clock.now
      let module = try HSRWasmModule(bytes: bytes)
      let loaded = clock.now
      if module.compiler.hasSuffix("Cranelift") {
        let output = try await module.runWASI(in: folder, fuel: module.engine.maximumFuel)
        print(
          "timing \(name) \(module.compiler) after \(waited.duration(to: loadStart)) in the background: "
            + "load \(loadStart.duration(to: loaded)), instantiate and run \(loaded.duration(to: clock.now))")
        return output
      }
      guard waited.duration(to: clock.now) < .seconds(240) else {
        Issue.record("Cranelift's build of \(name) never reached the disk cache")
        return ""
      }
      try await Task.sleep(for: .seconds(5))
    }
  }
}
