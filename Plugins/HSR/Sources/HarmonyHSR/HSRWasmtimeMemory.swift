#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// A Wasmtime instance's linear memory, read and written by the host; callers
/// check bounds against ``byteCount`` first. Its base address is read again
/// on every access, since growing the memory may move it.
struct HSRWasmtimeMemory {
  /// The store the memory lives in.
  let context: OpaquePointer
  /// The memory.
  var memory: wasmtime_memory_t

  /// The memory's current size in bytes.
  var byteCount: Int {
    withUnsafePointer(to: memory) { wasmtime_memory_data_size(context, $0) }
  }

  /// The `count` bytes at `offset`.
  func read(offset: UInt32, count: Int) -> Data {
    withUnsafePointer(to: memory) { memory in
      guard count > 0, let base = wasmtime_memory_data(context, memory) else { return Data() }
      return Data(bytes: base + Int(offset), count: count)
    }
  }

  /// Writes `data` at `offset`.
  func write(_ data: Data, at offset: UInt32) {
    withUnsafePointer(to: memory) { memory in
      guard !data.isEmpty, let base = wasmtime_memory_data(context, memory) else { return }
      data.withUnsafeBytes { bytes in
        UnsafeMutableRawBufferPointer(start: base + Int(offset), count: data.count).copyMemory(from: bytes)
      }
    }
  }
}
#endif
#endif
