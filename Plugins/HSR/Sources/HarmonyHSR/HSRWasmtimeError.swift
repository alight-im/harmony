#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// A failure Wasmtime reported: a compile or instantiation error, or a trap
/// (fuel running out, an `unreachable`, a memory access out of bounds), with
/// Wasmtime's own message and, for a module that keeps names, its backtrace.
struct HSRWasmtimeError: Error, LocalizedError, CustomStringConvertible {
  /// What Wasmtime said.
  let message: String

  init(message: String) { self.message = message }

  /// Takes ownership of `error` and deletes it.
  init(taking error: OpaquePointer) {
    var bytes = wasm_byte_vec_t()
    wasmtime_error_message(error, &bytes)
    message = Self.text(of: &bytes)
    wasmtime_error_delete(error)
  }

  /// Takes ownership of `trap` and deletes it.
  init(takingTrap trap: OpaquePointer) {
    var bytes = wasm_byte_vec_t()
    wasm_trap_message(trap, &bytes)
    message = Self.text(of: &bytes)
    wasm_trap_delete(trap)
  }

  var errorDescription: String? { message }

  var description: String { message }

  /// The text of a byte vector Wasmtime filled, without the terminating
  /// zero a trap's message carries; deletes the vector.
  private static func text(of bytes: inout wasm_byte_vec_t) -> String {
    defer { wasm_byte_vec_delete(&bytes) }
    guard let data = bytes.data, bytes.size > 0 else { return "Wasmtime gave no message." }
    var text = String(decoding: UnsafeRawBufferPointer(start: data, count: bytes.size), as: UTF8.self)
    while text.hasSuffix("\0") { text.removeLast() }
    return text
  }
}
#endif
#endif
