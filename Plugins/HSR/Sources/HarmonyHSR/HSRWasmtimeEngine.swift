#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// Wasmtime's engine in this process, which runs modules Cranelift has
/// compiled (PLUGIN_ARCHITECTURE.md, Engines).
///
/// A module runs in Wasmtime once Cranelift's build of it is in
/// ``HSRWasmtimeCodeCache``, which maps it from disk in a few hundredths of
/// a second. Until then it runs in WasmKit, and ``optimizeLater(_:key:)``
/// has Cranelift compile it in the background, at low priority on one
/// thread: compiling a script's 27 MB module takes far longer than WasmKit
/// takes to load it and run most scripts.
///
/// The engine meters fuel and checks an epoch, so a run can be stopped
/// inside code that never calls the host: ``advanceEpochs()`` ticks it
/// while a run is under way.
///
/// `@unchecked Sendable` because the C API hands the engine over as a raw
/// pointer: Wasmtime documents `Engine` as `Send` and `Sync`, safe to
/// compile with and increment the epoch of from any thread. The pointer is
/// never changed or freed; the engine lives as long as the process.
final class HSRWasmtimeEngine: @unchecked Sendable {
  /// The process's engine, or why Wasmtime would not create it.
  private static let created = Result { try HSRWasmtimeEngine() }

  /// The process's engine.
  ///
  /// - Throws: ``HSRWasmtimeError`` when Wasmtime rejected the configuration.
  static var shared: HSRWasmtimeEngine {
    get throws { try created.get() }
  }

  /// Cranelift's engine.
  private let engine: OpaquePointer
  /// Cranelift's builds on disk; nil when the process has no cache folder.
  private let codeCache: HSRWasmtimeCodeCache?

  /// How often the epoch advances while a run is under way: how long a
  /// stopped run may go on computing.
  static let epochInterval = Duration.milliseconds(10)

  private init() throws {
    engine = try Self.makeEngine()
    codeCache = HSRScriptCompiler.cacheDirectory().map {
      HSRWasmtimeCodeCache(
        directory: $0.appending(path: "Wasmtime/\(WASMTIME_VERSION)-cranelift", directoryHint: .isDirectory))
    }
  }

  /// Cranelift's build of the module with `key`, mapped from the disk cache,
  /// when it is there and loads.
  func cachedModule(_ key: String) -> HSRWasmtimeModule? {
    guard let codeCache, let file = codeCache.file(for: key) else { return nil }
    var module: OpaquePointer?
    if let error = wasmtime_module_deserialize_file(engine, file.path(percentEncoded: false), &module) {
      // A build this Wasmtime cannot load is dropped and made again.
      codeCache.discard(key, because: HSRWasmtimeError(taking: error))
      return nil
    }
    guard let module else { return nil }
    codeCache.markUsed(key)
    return HSRWasmtimeModule(taking: module, engine: engine, engines: self)
  }

  /// Queues the module `bytes` with `key` for Cranelift in the background;
  /// its build goes to the disk cache. Returns at once.
  func optimizeLater(_ bytes: Data, key: String) {
    codeCache?.optimizeLater(bytes, key: key) { bytes in
      try HSRWasmtimeEngine.shared.compile(bytes).serialized()
    }
  }

  /// Compiles a module with Cranelift on the calling thread, on one core:
  /// milliseconds for a small module, a minute or more for a script's.
  ///
  /// - Throws: ``HSRWasmtimeError`` with Wasmtime's message.
  func compile(_ bytes: Data) throws -> HSRWasmtimeModule {
    var module: OpaquePointer?
    let error = bytes.withUnsafeBytes { buffer in
      wasmtime_module_new(engine, buffer.bindMemory(to: UInt8.self).baseAddress, buffer.count, &module)
    }
    if let error { throw HSRWasmtimeError(taking: error) }
    guard let module else { throw HSRWasmtimeError(message: "Wasmtime compiled no module.") }
    return HSRWasmtimeModule(taking: module, engine: engine, engines: self)
  }

  /// Advances the engine's epoch every ``epochInterval`` until the calling
  /// task is cancelled, so running code sees a stop within a tick.
  func advanceEpochs() async {
    while true {
      do {
        try await Task.sleep(for: Self.epochInterval)
      } catch is CancellationError {
        // The run this ticked for has ended.
        return
      } catch {
        FileHandle.standardError.write(Data("hsr wasmtime: the epoch ticker stopped: \(error)\n".utf8))
        return
      }
      wasmtime_engine_increment_epoch(engine)
    }
  }

  /// A Cranelift engine with fuel and epoch interruption. It compiles on one
  /// thread: it runs in the background and must not take the machine's
  /// cores from the foreground.
  private static func makeEngine() throws -> OpaquePointer {
    guard let config = wasm_config_new() else { throw HSRWasmtimeError(message: "Wasmtime could not create a configuration.") }
    wasmtime_config_consume_fuel_set(config, true)
    wasmtime_config_epoch_interruption_set(config, true)
    wasmtime_config_strategy_set(config, wasmtime_strategy_t(WASMTIME_STRATEGY_CRANELIFT.rawValue))
    wasmtime_config_cranelift_opt_level_set(config, wasmtime_opt_level_t(WASMTIME_OPT_LEVEL_SPEED.rawValue))
    wasmtime_config_parallel_compilation_set(config, false)
    // The engine takes the configuration.
    guard let engine = wasm_engine_new_with_config(config) else {
      throw HSRWasmtimeError(message: "Wasmtime rejected the engine's configuration.")
    }
    return engine
  }
}
#endif
#endif
