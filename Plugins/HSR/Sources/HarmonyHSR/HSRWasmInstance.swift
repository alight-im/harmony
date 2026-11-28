#if os(macOS) || os(Linux)
import Foundation

/// One live instance of an ``HSRCompiledWasmModule``, valid only inside
/// ``HSRCompiledWasmModule/withInstance(_:_:)`` and on its thread.
protocol HSRWasmInstance {
  /// Runs the WASI `_start` export and answers the exit status the module
  /// gave (0 when it returned normally).
  ///
  /// - Throws: ``HSRWasmError/missingExport(_:)`` without `_start`; a trap,
  ///   fuel running out or cancellation as the engine's error, or the
  ///   `hsr.call` handler's own error.
  func start() throws -> UInt32

  /// Whether the module exports a function named `name`.
  func exportsFunction(_ name: String) -> Bool

  /// Calls the exported function `name` with `i32` arguments and answers
  /// its `i32` results.
  ///
  /// - Throws: ``HSRWasmError/missingExport(_:)``,
  ///   ``HSRWasmError/invalidResult(_:)`` for a result of another type, or
  ///   the engine's error for a trap.
  func call(_ name: String, _ arguments: [UInt32]) throws -> [UInt32]

  /// The module's exported `memory`, when it has one.
  var memory: (any HSRWasmGuestMemory)? { get }
}
#endif
