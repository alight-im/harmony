import Foundation
import HarmonyHSR
import Testing

/// What Wasmtime takes for the same script modules, first on Winch's build
/// and then on Cranelift's from the disk cache: loading the module, then
/// instantiating and running it, for a trivial script and a CPU-heavy one
/// (PLUGIN_ARCHITECTURE.md, Script speed). The times are printed; the check
/// is that both builds give the same output.
@Suite("HSR Wasmtime timing")
struct HSRWasmtimeTimingTests {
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

  @Test("Winch's and Cranelift's builds print the same output")
  func compareTiers() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-wasmtime-timing-\(UUID().uuidString)", directoryHint: .isDirectory)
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
      let loadStart = clock.now
      let module = try HSRWasmModule(bytes: bytes)
      let loaded = clock.now
      let first = try await module.runWASI(in: folder)
      print(
        "timing \(name) \(module.compiler): load \(loadStart.duration(to: loaded)), "
          + "instantiate and run \(loaded.duration(to: clock.now))")
      let optimized = try await Self.runOptimized(name, bytes: bytes, in: folder)
      #expect(first == optimized, "\(name) printed \(first) and \(optimized)")
    }
  }

  /// Loads the module again until Cranelift's background build is on disk
  /// (at most twenty minutes), then times loading and running that build.
  private static func runOptimized(_ name: String, bytes: Data, in folder: URL) async throws -> String {
    let clock = ContinuousClock()
    let waited = clock.now
    var module = try HSRWasmModule(bytes: bytes)
    while true {
      if let optimized = module.optimized() { module = optimized }
      if module.compiler.hasSuffix("Cranelift") {
        let loadStart = clock.now
        let cached = try HSRWasmModule(bytes: bytes)
        let loaded = clock.now
        let output = try await cached.runWASI(in: folder)
        print(
          "timing \(name) \(cached.compiler) after \(waited.duration(to: loadStart)) in the background: "
            + "load \(loadStart.duration(to: loaded)), instantiate and run \(loaded.duration(to: clock.now))")
        return output
      }
      guard waited.duration(to: clock.now) < .seconds(1200) else {
        Issue.record("Cranelift's build of \(name) never reached the disk cache")
        return ""
      }
      try await Task.sleep(for: .seconds(5))
    }
  }
}
