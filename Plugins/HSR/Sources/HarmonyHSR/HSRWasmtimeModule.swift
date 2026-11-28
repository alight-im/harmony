#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// A module Wasmtime compiled to machine code (PLUGIN_ARCHITECTURE.md,
/// Engine): by Winch when the module is new, or by Cranelift, mapped from
/// the disk cache. Every run instantiates it afresh.
///
/// `@unchecked Sendable` because the C API hands the module over as a raw
/// pointer: Wasmtime documents `Module` as `Send` and `Sync`, immutable once
/// compiled and safe to instantiate from any thread, and this class only
/// ever reads it and deletes it once, in `deinit`.
final class HSRWasmtimeModule: @unchecked Sendable {
  /// The compiled module.
  private let module: OpaquePointer
  /// The engine it was compiled for; every store that runs it uses this one.
  private let wasmEngine: OpaquePointer
  /// Which of Wasmtime's compilers built it.
  let tier: HSRWasmtimeTier
  /// The module's key in the disk cache.
  let cacheKey: String
  /// The process's engines, which advance the epoch the module's code checks.
  private let engines: HSRWasmtimeEngine

  /// Wraps a module Wasmtime compiled or deserialized for `wasmEngine`,
  /// taking ownership of it.
  init(
    taking module: OpaquePointer, engine wasmEngine: OpaquePointer, tier: HSRWasmtimeTier,
    cacheKey: String, engines: HSRWasmtimeEngine
  ) {
    self.module = module
    self.wasmEngine = wasmEngine
    self.tier = tier
    self.cacheKey = cacheKey
    self.engines = engines
  }

  /// Keeps the module's running code interruptible until the calling task
  /// is cancelled: its code checks for a stop when the epoch advances.
  func keepInterruptible() async { await engines.advanceEpochs() }

  /// Cranelift's build of this module from the disk cache, once it is there,
  /// for a module Winch built; nil otherwise.
  func optimizedBuild() -> HSRWasmtimeModule? {
    guard tier == .baseline else { return nil }
    return engines.cachedModule(cacheKey)
  }

  deinit { wasmtime_module_delete(module) }

  /// The module's machine code in Wasmtime's serialized form, for the disk
  /// cache.
  func serialized() throws -> Data {
    var bytes = wasm_byte_vec_t()
    if let error = wasmtime_module_serialize(module, &bytes) { throw HSRWasmtimeError(taking: error) }
    defer { wasm_byte_vec_delete(&bytes) }
    guard let data = bytes.data else { return Data() }
    return Data(bytes: data, count: bytes.size)
  }

  /// Instantiates the module as `setup` describes, runs `body` with the
  /// instance on the calling thread, and releases the instance afterwards.
  ///
  /// - Throws: Wasmtime's instantiation error, or what `body` throws. An
  ///   error the `hsr.call` handler or the epoch check threw (such as
  ///   ``HSRWasmError/cancelled``) surfaces as itself.
  func withInstance<Result>(
    _ setup: HSRWasmInstanceSetup, _ body: (HSRWasmtimeInstance) throws -> Result
  ) throws -> Result {
    let state = HSRWasmtimeRunState(setup: setup)
    return try withExtendedLifetime(state) {
      guard let store = wasmtime_store_new(wasmEngine, nil, nil) else {
        throw HSRWasmtimeError(message: "Wasmtime could not create a store.")
      }
      defer { wasmtime_store_delete(store) }
      let context = wasmtime_store_context(store)!
      wasmtime_store_limiter(
        store, Int64(setup.memoryBytes), Int64(HSRWasmModule.maximumTableElements), -1, -1, -1)
      if let error = wasmtime_context_set_fuel(context, setup.fuel) { throw HSRWasmtimeError(taking: error) }
      wasmtime_context_set_epoch_deadline(context, 1)
      wasmtime_store_epoch_deadline_callback(store, HSRWasmtimeRunState.epochCallback, state.pointer, nil)
      try configureWASI(setup, state: state, context: context)

      guard let linker = wasmtime_linker_new(wasmEngine) else {
        throw HSRWasmtimeError(message: "Wasmtime could not create a linker.")
      }
      defer { wasmtime_linker_delete(linker) }
      if let error = wasmtime_linker_define_wasi(linker) { throw HSRWasmtimeError(taking: error) }
      if setup.hostCall != nil { try defineHostCall(in: linker, state: state) }

      var instance = wasmtime_instance_t()
      var trap: OpaquePointer?
      if let error = wasmtime_linker_instantiate(linker, context, module, &instance, &trap) {
        throw state.error(for: HSRWasmtimeError(taking: error))
      }
      if let trap { throw state.error(for: HSRWasmtimeError(takingTrap: trap)) }
      return try body(HSRWasmtimeInstance(context: context, instance: instance, state: state))
    }
  }

  /// Gives the store its WASI context: the arguments, no environment, an
  /// empty standard input, output to ``HSRWasmtimeRunState/output`` and the
  /// Work folder, if any, as `/work`.
  private func configureWASI(
    _ setup: HSRWasmInstanceSetup, state: HSRWasmtimeRunState, context: OpaquePointer
  ) throws {
    guard let wasi = wasi_config_new() else { throw HSRWasmtimeError(message: "Wasmtime could not create a WASI context.") }
    var owned = true
    defer { if owned { wasi_config_delete(wasi) } }
    let arguments = setup.arguments.map { strdup($0) }
    defer { arguments.forEach { free($0) } }
    var pointers = arguments.map { UnsafePointer($0) }
    guard wasi_config_set_argv(wasi, pointers.count, &pointers) else {
      throw HSRWasmtimeError(message: "Wasmtime rejected the WASI arguments \(setup.arguments).")
    }
    if setup.output != nil {
      wasi_config_set_stdout_custom(wasi, HSRWasmtimeRunState.outputCallback, state.pointer, nil)
      wasi_config_set_stderr_custom(wasi, HSRWasmtimeRunState.outputCallback, state.pointer, nil)
    }
    if let folder = setup.workFolder {
      let path = folder.standardizedFileURL.path(percentEncoded: false)
      guard wasi_config_preopen_dir(wasi, path, "/work", true) else {
        throw HSRWasmtimeError(message: "Wasmtime could not open the Work folder \(path).")
      }
    }
    owned = false
    if let error = wasmtime_context_set_wasi(context, wasi) { throw HSRWasmtimeError(taking: error) }
  }

  /// Links `hsr.call(i32, i32, i32, i32) -> i32` to the run's handler.
  private func defineHostCall(in linker: OpaquePointer, state: HSRWasmtimeRunState) throws {
    var parameters = wasm_valtype_vec_t()
    var results = wasm_valtype_vec_t()
    var parameterTypes: [OpaquePointer?] = (0..<4).map { _ in wasm_valtype_new(wasm_valkind_t(WASM_I32.rawValue)) }
    var resultTypes: [OpaquePointer?] = [wasm_valtype_new(wasm_valkind_t(WASM_I32.rawValue))]
    wasm_valtype_vec_new(&parameters, parameterTypes.count, &parameterTypes)
    wasm_valtype_vec_new(&results, resultTypes.count, &resultTypes)
    guard let type = wasm_functype_new(&parameters, &results) else {
      throw HSRWasmtimeError(message: "Wasmtime could not describe hsr.call.")
    }
    defer { wasm_functype_delete(type) }
    if let error = wasmtime_linker_define_func(
      linker, "hsr", 3, "call", 4, type, HSRWasmtimeRunState.hostCallCallback, state.pointer, nil)
    {
      throw HSRWasmtimeError(taking: error)
    }
  }
}
#endif
#endif
