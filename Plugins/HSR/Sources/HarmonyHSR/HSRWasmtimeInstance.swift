#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// One Wasmtime instance in its store, valid only inside
/// ``HSRWasmtimeModule/withInstance(_:_:)`` and on its thread.
struct HSRWasmtimeInstance {
  /// The store's context.
  let context: OpaquePointer
  /// The instance.
  let instance: wasmtime_instance_t
  /// The store's callback state, which keeps a callback's own error.
  let state: HSRWasmtimeRunState

  /// Runs the WASI `_start` export and answers the exit status the module
  /// gave (0 when it returned normally).
  ///
  /// - Throws: ``HSRWasmError/missingExport(_:)`` without `_start`; a trap,
  ///   fuel running out or cancellation as Wasmtime's error, or the
  ///   `hsr.call` handler's own error.
  func start() throws -> UInt32 {
    let function = try exportedFunction("_start")
    var trap: OpaquePointer?
    let error = withUnsafePointer(to: function) { wasmtime_func_call(context, $0, nil, 0, nil, 0, &trap) }
    if let error {
      // `proc_exit` ends the run as an error carrying the status.
      var status: Int32 = 0
      if wasmtime_error_exit_status(error, &status) {
        wasmtime_error_delete(error)
        try state.throwUnreportedFailure()
        return UInt32(bitPattern: status)
      }
      throw state.error(for: HSRWasmtimeError(taking: error))
    }
    if let trap { throw state.error(for: HSRWasmtimeError(takingTrap: trap)) }
    try state.throwUnreportedFailure()
    return 0
  }

  /// Whether the module exports a function named `name`.
  func exportsFunction(_ name: String) -> Bool {
    guard var item = export(name) else { return false }
    defer { wasmtime_extern_delete(&item) }
    return item.kind == wasmtime_extern_kind_t(WASMTIME_EXTERN_FUNC)
  }

  /// Calls the exported function `name` with `i32` arguments and answers
  /// its `i32` results.
  ///
  /// - Throws: ``HSRWasmError/missingExport(_:)``,
  ///   ``HSRWasmError/invalidResult(_:)`` for a result of another type, or
  ///   Wasmtime's error for a trap.
  func call(_ name: String, _ arguments: [UInt32]) throws -> [UInt32] {
    let function = try exportedFunction(name)
    let resultCount = withUnsafePointer(to: function) { function -> Int in
      guard let type = wasmtime_func_type(context, function) else { return 0 }
      defer { wasm_functype_delete(type) }
      return wasm_functype_results(type)?.pointee.size ?? 0
    }
    let parameters = arguments.map { argument in
      var value = wasmtime_val_t()
      value.kind = wasmtime_valkind_t(WASMTIME_I32)
      value.of.i32 = Int32(bitPattern: argument)
      return value
    }
    var results = [wasmtime_val_t](repeating: wasmtime_val_t(), count: resultCount)
    var trap: OpaquePointer?
    let error = withUnsafePointer(to: function) { function in
      wasmtime_func_call(context, function, parameters, parameters.count, &results, results.count, &trap)
    }
    if let error { throw state.error(for: HSRWasmtimeError(taking: error)) }
    if let trap { throw state.error(for: HSRWasmtimeError(takingTrap: trap)) }
    return try results.map { result in
      guard result.kind == wasmtime_valkind_t(WASMTIME_I32) else { throw HSRWasmError.invalidResult(name) }
      return UInt32(bitPattern: result.of.i32)
    }
  }

  /// The module's exported `memory`, when it has one.
  var memory: HSRWasmtimeMemory? {
    guard var item = export("memory") else { return nil }
    defer { wasmtime_extern_delete(&item) }
    guard item.kind == wasmtime_extern_kind_t(WASMTIME_EXTERN_MEMORY) else { return nil }
    return HSRWasmtimeMemory(context: context, memory: item.of.memory)
  }

  /// The exported function `name`.
  private func exportedFunction(_ name: String) throws -> wasmtime_func_t {
    guard var item = export(name) else { throw HSRWasmError.missingExport(name) }
    defer { wasmtime_extern_delete(&item) }
    guard item.kind == wasmtime_extern_kind_t(WASMTIME_EXTERN_FUNC) else { throw HSRWasmError.missingExport(name) }
    return item.of.func
  }

  /// The export `name`, of whatever kind; the caller deletes it.
  private func export(_ name: String) -> wasmtime_extern_t? {
    var item = wasmtime_extern_t()
    let found = withUnsafePointer(to: instance) { instance in
      wasmtime_instance_export_get(context, instance, name, name.utf8.count, &item)
    }
    return found ? item : nil
  }
}
#endif
#endif
