#if os(macOS) || os(Linux)
#if canImport(WasmKit)
import Foundation
import WasmKit

/// A WasmKit instance's linear memory, seen through ``HSRWasmGuestMemory``.
struct HSRWasmKitMemory: HSRWasmGuestMemory {
  /// The instance's memory.
  let memory: Memory

  var byteCount: Int { memory.byteCount }

  func read(offset: UInt32, count: Int) -> Data {
    memory.withUnsafeBufferPointer(offset: UInt(offset), count: count) { Data($0) }
  }

  func write(_ data: Data, at offset: UInt32) {
    data.withUnsafeBytes { bytes in
      memory.withUnsafeMutableBufferPointer(offset: UInt(offset), count: data.count) { destination in
        destination.copyMemory(from: bytes)
      }
    }
  }
}
#endif
#endif
