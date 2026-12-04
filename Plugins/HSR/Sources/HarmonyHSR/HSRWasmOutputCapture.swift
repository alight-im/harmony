#if os(macOS) || os(Linux)
import Foundation

/// Collects what a script writes through a pipe: the last ``limit`` bytes
/// for its answer, and every chunk as it arrives for the live output
/// (docs/DATA.md, Background jobs).
///
/// `@unchecked Sendable` because ``readToEnd()`` runs on a reader task while
/// the run writes into the pipe and ``closeWriter()`` ends it from the
/// caller: the pipe's two ends are separate file handles, each used from one
/// place, and the stored properties never change.
final class HSRWasmOutputCapture: @unchecked Sendable {
  private let pipe: Pipe
  private let limit: Int
  /// Hears each chunk as the script writes it.
  private let live: (@Sendable (Data) -> Void)?

  init(pipe: Pipe, limit: Int, live: (@Sendable (Data) -> Void)?) {
    self.pipe = pipe
    self.limit = max(0, limit)
    self.live = live
  }

  /// The pipe's write end, the run's standard output and error.
  var writer: FileHandle { pipe.fileHandleForWriting }

  /// Reads until the write end closes; answers the last ``limit`` bytes,
  /// marked when earlier output was dropped.
  func readToEnd() -> String {
    var bytes = Data()
    var didTruncate = false
    while true {
      // What is there now: `readData(ofLength:)` would wait for the full length.
      let chunk = pipe.fileHandleForReading.availableData
      guard !chunk.isEmpty else { break }
      live?(chunk)
      bytes.append(chunk)
      if bytes.count > limit {
        didTruncate = true
        bytes = Data(bytes.suffix(limit))
      }
    }
    let text = String(decoding: bytes, as: UTF8.self)
    return didTruncate ? "[Earlier output omitted.]\n\(text)" : text
  }

  /// Closes the write end, which lets ``readToEnd()`` see the end of the output.
  func closeWriter() throws { try pipe.fileHandleForWriting.close() }
}
#endif
