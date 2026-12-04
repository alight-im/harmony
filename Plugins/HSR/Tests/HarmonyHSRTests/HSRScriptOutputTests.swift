import Foundation
import Testing

@testable import HarmonyHSR

/// A script's printout reaches its answer, or the run says why it did not.
@Suite("Script output")
struct HSRScriptOutputTests {
  /// Prints `hello` and ends normally, whatever the write answers, as
  /// Swift's `print` does.
  private static let printsHello = """
    (module
      (import "wasi_snapshot_preview1" "fd_write" (func $write (param i32 i32 i32 i32) (result i32)))
      (memory (export "memory") 1)
      (data (i32.const 0) "\\10\\00\\00\\00\\05\\00\\00\\00")
      (data (i32.const 16) "hello")
      (func (export "_start")
        (drop (call $write (i32.const 1) (i32.const 0) (i32.const 1) (i32.const 32)))))
    """

  @Test("what a script prints is its output")
  func printedTextArrives() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-output-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    #expect(try await HSRWasmModule(bytes: Data(wat2wasm(Self.printsHello))).runWASI(in: folder) == "hello")
  }

  @Test("output that cannot be written fails the run instead of vanishing")
  func lostOutputIsReported() throws {
    let module = try HSRWasmtimeEngine.shared.module(Data(wat2wasm(Self.printsHello)))
    // Open for reading only, so every write is refused.
    let refusing = try FileHandle(forReadingFrom: URL(filePath: "/dev/null"))
    let setup = HSRWasmInstanceSetup(
      arguments: ["harmony-script"], workFolder: nil, output: refusing, fuel: HSRWasmModule.defaultFuel,
      memoryBytes: HSRWasmModule.maximumMemoryBytes, cancellation: HSRCancellationToken(), hostCall: nil)
    #expect(throws: (any Error).self) { try module.withInstance(setup) { try $0.start() } }
    try refusing.close()
  }
}
