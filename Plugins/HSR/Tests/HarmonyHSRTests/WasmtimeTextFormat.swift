import CWasmtime
import Foundation

/// Wasmtime's text-format compiler (`wasmtime_wat2wasm`) failed on a test's
/// module; the message is Wasmtime's.
struct WasmtimeTextFormatError: Error, CustomStringConvertible {
  let description: String
}

/// The binary of a module written in WebAssembly's text format, compiled by
/// Wasmtime's own `wasmtime_wat2wasm`.
///
/// - Throws: ``WasmtimeTextFormatError`` with Wasmtime's message.
func wat2wasm(_ text: String) throws -> [UInt8] {
  var bytes = wasm_byte_vec_t()
  let error = text.withCString { wasmtime_wat2wasm($0, strlen($0), &bytes) }
  if let error {
    var message = wasm_byte_vec_t()
    wasmtime_error_message(error, &message)
    let text = message.data.map { String(decoding: UnsafeRawBufferPointer(start: $0, count: message.size), as: UTF8.self) } ?? ""
    wasm_byte_vec_delete(&message)
    wasmtime_error_delete(error)
    throw WasmtimeTextFormatError(description: text)
  }
  defer { wasm_byte_vec_delete(&bytes) }
  guard let data = bytes.data else { return [] }
  return Array(UnsafeRawBufferPointer(start: data, count: bytes.size))
}
