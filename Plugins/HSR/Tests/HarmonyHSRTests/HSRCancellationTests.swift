import Foundation
import HarmonyHSR
import Testing

/// A stopped script's host-side file work ends with it instead of running
/// on and making later scripts wait (stop_script).
@Suite("HSR cancellation")
struct HSRCancellationTests {
  @Test("cancelling mid-scan stops a file search")
  func cancellationStopsSearch() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let counter = CheckCounter(until: 3)
    let files = HSRFileSystem(root: folder) { counter.next() }
    #expect(throws: HSRFileError.cancelled) {
      _ = try files.search("needle").in(".").run()
    }
    // The scan stopped where the token read cancelled — a full walk checks
    // every folder and file, hundreds of checks here.
    #expect(counter.calls < 20, "stopped after \(counter.calls) checks")
  }

  @Test("a search that is never cancelled walks the whole folder")
  func searchCompletesWhenNotCancelled() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let files = HSRFileSystem(root: folder)
    let result = try files.search("needle").in(".").run()
    #expect(result.total == HSRCancellationTests.fileCount, "found \(result.total)")
  }

  /// A run's own stop token cancels host work mid-call the way stop_script
  /// does: a search this size is still scanning when the stop arrives, so a
  /// finished run would mean the stop changed nothing.
  @Test("stopping a script ends its running search")
  func stopEndsRunningSearch() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-stop-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    // ~140 MB in 20M lines: the scan takes far longer than the stop's delay.
    try String(repeating: "needle\n", count: 20_000_000).write(
      to: folder.appending(path: "big.txt"), atomically: true, encoding: .utf8)

    let script = """
      print("starting the search")
      print(try HSR.files.search("needle").in(".").limit(1).run().total)
      """
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: 600)
    let module = try HSRWasmModule(bytes: bytes)

    let token = HSRCancellationToken()
    let router = HSRCapabilityRouter(
      workFolder: folder, timeoutSeconds: 120, cancellation: token)
    let run = Task {
      try await module.runWASI(in: folder, fuel: HSRWasmModule.defaultFuel, capabilities: router)
    }
    // The module's start takes a moment or two; the search scans for much
    // longer. A stop this early still lands while the call runs — or, on a
    // loaded machine, at its door, which the same token answers the same way.
    try await Task.sleep(for: .seconds(4))
    token.cancel()
    do {
      _ = try await run.value
      Issue.record("the stopped run finished")
    } catch {
      // The run ends as a cancellation — either the host call's door check
      // or the scan's own — never a finished total.
      let text = (error as? any LocalizedError)?.errorDescription ?? "\(error)"
      #expect(text.contains("cancel"), "\(text)")
    }
  }

  /// Twenty folders of twenty files each, every file holding `needle`.
  private static let fileCount = 400

  private func temporaryFolder() throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: "hsr-cancel-\(UUID().uuidString)", directoryHint: .isDirectory)
    for outer in 0..<20 {
      for inner in 0..<20 {
        let file = folder.appending(path: "f\(outer)/file-\(inner).txt")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "needle\n".write(to: file, atomically: true, encoding: .utf8)
      }
    }
    return folder
  }

  /// Answers whether the run is cancelled: false until `until` checks have
  /// passed, then true — a stop arriving while a scan is underway.
  private final class CheckCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var checked = 0
    private let until: Int

    init(until: Int) { self.until = until }

    func next() -> Bool {
      lock.lock()
      checked += 1
      let checked = self.checked
      lock.unlock()
      return checked > until
    }

    var calls: Int {
      lock.lock()
      defer { lock.unlock() }
      return checked
    }
  }
}
