#if os(macOS) || os(Linux)
import Foundation

/// The WebAssembly engine an ``HSRWasmModule`` runs in
/// (PLUGIN_ARCHITECTURE.md, Engines).
///
/// Wasmtime compiles modules to machine code and is the engine wherever its
/// prebuilt C library exists (macOS on arm64 and x86_64, glibc Linux on
/// x86_64 and aarch64). WasmKit, a pure-Swift interpreter, is the fallback
/// everywhere else, so Windows, Android and the web stay reachable. Both run
/// the same modules with the same host ABI, limits and errors.
public enum HSRWasmEngine: Sendable, Hashable, CustomStringConvertible {
  #if canImport(CWasmtime)
    /// Wasmtime, running Cranelift's builds from the disk cache.
    case wasmtime
  #endif
  #if canImport(WasmKit)
    /// WasmKit's interpreter.
    case wasmKit
  #endif

  /// The engine this build runs modules in: Wasmtime where it exists,
  /// otherwise WasmKit.
  public static var preferred: HSRWasmEngine {
    #if canImport(CWasmtime)
      .wasmtime
    #else
      .wasmKit
    #endif
  }

  /// Every engine this build has, for comparing them.
  public static var available: [HSRWasmEngine] {
    var engines: [HSRWasmEngine] = []
    #if canImport(CWasmtime)
      engines.append(.wasmtime)
    #endif
    #if canImport(WasmKit)
      engines.append(.wasmKit)
    #endif
    return engines
  }

  /// About how much fuel the engine burns in a second of a script's
  /// computing on an M1: fuel is counted per WebAssembly instruction, and
  /// machine code runs far more of them in a second than the interpreter.
  public var fuelPerSecond: UInt64 {
    switch self {
    #if canImport(CWasmtime)
      case .wasmtime: 2_500_000_000
    #endif
    #if canImport(WasmKit)
      case .wasmKit: 200_000_000
    #endif
    }
  }

  /// The most fuel one run may spend, whatever its timeout: about
  /// ``maximumComputeSeconds`` of computing in this engine.
  public var maximumFuel: UInt64 { fuelPerSecond * HSRWasmModule.maximumComputeSeconds }

  public var description: String {
    switch self {
    #if canImport(CWasmtime)
      case .wasmtime: "Wasmtime"
    #endif
    #if canImport(WasmKit)
      case .wasmKit: "WasmKit"
    #endif
    }
  }

  /// A checked binary readied in the engine that runs it soonest: Wasmtime
  /// when Cranelift's build is in the disk cache; otherwise WasmKit, which
  /// loads a module in a few hundredths of a second, while Cranelift builds
  /// it in the background for later loads and for the WasmKit module's own
  /// later runs (``HSRCompiledWasmModule/optimizedBuild()``).
  static func readied(_ bytes: Data) throws -> any HSRCompiledWasmModule {
    #if canImport(CWasmtime)
      let wasmtime = try HSRWasmtimeEngine.shared
      let key = HSRWasmtimeCodeCache.key(for: bytes)
      if let module = wasmtime.cachedModule(key) { return module }
      wasmtime.optimizeLater(bytes, key: key)
      return try HSRWasmKitModule(bytes: bytes) { wasmtime.cachedModule(key) }
    #else
      return try HSRWasmKitModule(bytes: bytes)
    #endif
  }

  /// Compiles or parses a module's checked binary in this engine, now.
  func compile(_ bytes: Data) throws -> any HSRCompiledWasmModule {
    switch self {
    #if canImport(CWasmtime)
      case .wasmtime:
        let wasmtime = try HSRWasmtimeEngine.shared
        let key = HSRWasmtimeCodeCache.key(for: bytes)
        return try wasmtime.cachedModule(key) ?? wasmtime.compile(bytes)
    #endif
    #if canImport(WasmKit)
      case .wasmKit: return try HSRWasmKitModule(bytes: bytes)
    #endif
    }
  }
}
#endif
