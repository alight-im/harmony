#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// A Wasmtime instance's linear memory, seen through ``HSRWasmGuestMemory``.
/// Its base address is read again on every access, since growing the memory
/// may move it.
struct HSRWasmtimeMemory: HSRWasmGuestMemory {
  /// The store the memory lives in.
  let context: OpaquePointer
  /// The memory.
  var memory: wasmtime_memory_t

  var byteCount: Int {
    withUnsafePointer(to: memory) { wasmtime_memory_data_size(context, $0) }
  }

  func read(offset: UInt32, count: Int) -> Data {
    withUnsafePointer(to: memory) { memory in
      guard count > 0, let base = wasmtime_memory_data(context, memory) else { return Data() }
      return Data(bytes: base + Int(offset), count: count)
    }
  }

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
