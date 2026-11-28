#if os(macOS) || os(Linux)
import Foundation

/// A running module's linear memory, read and written by the host. Callers
/// check bounds against ``byteCount`` first.
protocol HSRWasmGuestMemory {
  /// The memory's current size in bytes.
  var byteCount: Int { get }

  /// The `count` bytes at `offset`.
  func read(offset: UInt32, count: Int) -> Data

  /// Writes `data` at `offset`.
  func write(_ data: Data, at offset: UInt32)
}
#endif
