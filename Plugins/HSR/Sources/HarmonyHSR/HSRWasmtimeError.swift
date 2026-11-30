#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// A failure Wasmtime reported: a compile or instantiation error with
/// Wasmtime's own message, or a trap (fuel running out, an `unreachable`, a
/// memory access out of bounds) described by what it means for the code
/// that ran.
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
  ///
  /// A WebAssembly trap is described by its code: what the module did
  /// (Swift's runtime stopped it, it read outside its memory, it ran out of
  /// fuel), not Wasmtime's dump of frame addresses, which a script's
  /// stripped module cannot name. A trap without a code (one a host
  /// callback raised) keeps Wasmtime's message.
  init(takingTrap trap: OpaquePointer) {
    defer { wasm_trap_delete(trap) }
    var code = wasmtime_trap_code_t()
    if wasmtime_trap_code(trap, &code), let reason = Self.reason(of: code) {
      message = reason
      return
    }
    var bytes = wasm_byte_vec_t()
    wasm_trap_message(trap, &bytes)
    message = Self.text(of: &bytes)
  }

  /// What a trap with `code` means for the code that ran; nil for a code
  /// this table does not know, which then keeps Wasmtime's message.
  static func reason(of code: wasmtime_trap_code_t) -> String? {
    switch Int(code) {
    case Int(WASMTIME_TRAP_CODE_UNREACHABLE_CODE_REACHED.rawValue):
      "its own code hit a Swift runtime error (the fatal error printed above, such as an index out of range, a failed precondition or an uncaught error)"
    case Int(WASMTIME_TRAP_CODE_STACK_OVERFLOW.rawValue):
      "it overflowed its stack (endless recursion)"
    case Int(WASMTIME_TRAP_CODE_MEMORY_OUT_OF_BOUNDS.rawValue), Int(WASMTIME_TRAP_CODE_HEAP_MISALIGNED.rawValue):
      "it accessed memory outside its own (an unsafe pointer gone wrong)"
    case Int(WASMTIME_TRAP_CODE_INTEGER_OVERFLOW.rawValue):
      "an integer overflowed"
    case Int(WASMTIME_TRAP_CODE_INTEGER_DIVISION_BY_ZERO.rawValue):
      "it divided an integer by zero"
    case Int(WASMTIME_TRAP_CODE_BAD_CONVERSION_TO_INTEGER.rawValue):
      "it converted a value that does not fit to an integer"
    case Int(WASMTIME_TRAP_CODE_OUT_OF_FUEL.rawValue):
      "it used up its computing budget (an endless loop, or more work than one run allows)"
    case Int(WASMTIME_TRAP_CODE_INTERRUPT.rawValue):
      "it was interrupted"
    default:
      nil
    }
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
