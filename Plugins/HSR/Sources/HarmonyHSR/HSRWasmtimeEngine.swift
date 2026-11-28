#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// Wasmtime's two compilers in this process and the tiering between them
/// (PLUGIN_ARCHITECTURE.md, Engine).
///
/// A module whose Cranelift build is in ``HSRWasmtimeCodeCache`` is mapped
/// from disk in a few hundredths of a second. Any other module is compiled
/// by Winch, about 1.4 s for a script's 27 MB module, and runs at once,
/// while Cranelift compiles it in the background, at low priority on one
/// thread, for its later loads and for the Winch build's own later runs.
///
/// Both engines meter fuel and check an epoch, so a run can be stopped
/// inside code that never calls the host: ``advanceEpochs()`` ticks them
/// while a run is under way.
///
/// `@unchecked Sendable` because the C API hands the engines over as raw
/// pointers: Wasmtime documents `Engine` as `Send` and `Sync`, safe to
/// compile with and increment the epoch of from any thread. The pointers are
/// never changed or freed; the engines live as long as the process.
final class HSRWasmtimeEngine: @unchecked Sendable {
  /// The process's engines, or why Wasmtime would not create them.
  private static let created = Result { try HSRWasmtimeEngine() }

  /// The process's engines.
  ///
  /// - Throws: ``HSRWasmtimeError`` when Wasmtime rejected the configuration.
  static var shared: HSRWasmtimeEngine {
    get throws { try created.get() }
  }

  /// Winch's engine, for new modules.
  private let baseline: OpaquePointer
  /// Cranelift's engine, for the background builds and the cached ones.
  private let optimized: OpaquePointer
  /// Cranelift's builds on disk; nil when the process has no cache folder.
  private let codeCache: HSRWasmtimeCodeCache?

  /// How often the epoch advances while a run is under way: how long a
  /// stopped run may go on computing.
  static let epochInterval = Duration.milliseconds(10)

  private init() throws {
    baseline = try Self.makeEngine(.baseline)
    optimized = try Self.makeEngine(.optimized)
    codeCache = HSRScriptCompiler.cacheDirectory().map {
      HSRWasmtimeCodeCache(
        directory: $0.appending(path: "Wasmtime/\(WASMTIME_VERSION)-cranelift", directoryHint: .isDirectory))
    }
  }

  /// The compiled module for a checked binary: Cranelift's build from the
  /// disk cache when it is there; otherwise Winch's, compiled now, with
  /// Cranelift's queued in the background.
  ///
  /// - Throws: ``HSRWasmtimeError`` with Wasmtime's message for a module it
  ///   cannot compile.
  func module(_ bytes: Data) throws -> HSRWasmtimeModule {
    let key = HSRWasmtimeCodeCache.key(for: bytes)
    if let module = cachedModule(key) { return module }
    let module = try compile(bytes, tier: .baseline, cacheKey: key)
    codeCache?.optimizeLater(bytes, key: key) { bytes in
      try HSRWasmtimeEngine.shared.compile(bytes, tier: .optimized, cacheKey: key).serialized()
    }
    return module
  }

  /// Cranelift's build of the module with `key`, mapped from the disk cache,
  /// when it is there and loads.
  func cachedModule(_ key: String) -> HSRWasmtimeModule? {
    guard let codeCache, let file = codeCache.file(for: key) else { return nil }
    var module: OpaquePointer?
    if let error = wasmtime_module_deserialize_file(optimized, file.path(percentEncoded: false), &module) {
      // A build this Wasmtime cannot load is dropped and made again.
      codeCache.discard(key, because: HSRWasmtimeError(taking: error))
      return nil
    }
    guard let module else { return nil }
    codeCache.markUsed(key)
    return HSRWasmtimeModule(taking: module, engine: optimized, tier: .optimized, cacheKey: key, engines: self)
  }

  /// Compiles a module with `tier`'s compiler, on the calling thread.
  ///
  /// - Throws: ``HSRWasmtimeError`` with Wasmtime's message.
  func compile(_ bytes: Data, tier: HSRWasmtimeTier, cacheKey: String) throws -> HSRWasmtimeModule {
    let engine = tier == .baseline ? baseline : optimized
    var module: OpaquePointer?
    let error = bytes.withUnsafeBytes { buffer in
      wasmtime_module_new(engine, buffer.bindMemory(to: UInt8.self).baseAddress, buffer.count, &module)
    }
    if let error { throw HSRWasmtimeError(taking: error) }
    guard let module else { throw HSRWasmtimeError(message: "Wasmtime compiled no module.") }
    return HSRWasmtimeModule(taking: module, engine: engine, tier: tier, cacheKey: cacheKey, engines: self)
  }

  /// Advances both engines' epoch every ``epochInterval`` until the calling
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
      wasmtime_engine_increment_epoch(baseline)
      wasmtime_engine_increment_epoch(optimized)
    }
  }

  /// An engine with fuel and epoch interruption, compiling with `tier`'s
  /// compiler. Cranelift's compiles on one thread: it runs in the
  /// background and must not take the machine's cores from the foreground.
  private static func makeEngine(_ tier: HSRWasmtimeTier) throws -> OpaquePointer {
    guard let config = wasm_config_new() else { throw HSRWasmtimeError(message: "Wasmtime could not create a configuration.") }
    wasmtime_config_consume_fuel_set(config, true)
    wasmtime_config_epoch_interruption_set(config, true)
    switch tier {
    case .baseline:
      wasmtime_config_strategy_set(config, wasmtime_strategy_t(WASMTIME_STRATEGY_WINCH.rawValue))
    case .optimized:
      wasmtime_config_strategy_set(config, wasmtime_strategy_t(WASMTIME_STRATEGY_CRANELIFT.rawValue))
      wasmtime_config_cranelift_opt_level_set(config, wasmtime_opt_level_t(WASMTIME_OPT_LEVEL_SPEED.rawValue))
      wasmtime_config_parallel_compilation_set(config, false)
    }
    // The engine takes the configuration.
    guard let engine = wasm_engine_new_with_config(config) else {
      throw HSRWasmtimeError(message: "Wasmtime rejected the \(tier) engine's configuration.")
    }
    return engine
  }
}
#endif
#endif
