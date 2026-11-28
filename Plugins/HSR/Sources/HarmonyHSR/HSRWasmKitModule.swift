#if os(macOS) || os(Linux)
#if canImport(WasmKit)
import Foundation
@_spi(Fuzzing) import WasmKit
import WasmKitWASI

/// A module parsed by WasmKit, the interpreter HSR falls back to where
/// Wasmtime is not available (PLUGIN_ARCHITECTURE.md, Engines).
///
/// WasmKit parses the whole module once, here; every instance sets up its
/// functions again in a fresh store.
struct HSRWasmKitModule: HSRCompiledWasmModule {
  /// The parsed module every instance comes from.
  private let module: Module
  /// Answers a faster build of the same module once one exists (Wasmtime's
  /// Cranelift build in the disk cache); nil when nothing can replace it.
  private let fasterBuild: (@Sendable () -> (any HSRCompiledWasmModule)?)?

  var engine: HSRWasmEngine { .wasmKit }

  /// Parses a checked module binary.
  ///
  /// - Throws: WasmKit's parse error for a malformed module.
  init(bytes: Data, fasterBuild: (@Sendable () -> (any HSRCompiledWasmModule)?)? = nil) throws {
    module = try parseWasm(bytes: Array(bytes))
    self.fasterBuild = fasterBuild
  }

  func keepInterruptible() async {}

  func optimizedBuild() -> (any HSRCompiledWasmModule)? { fasterBuild?() }

  func withInstance<Result>(
    _ setup: HSRWasmInstanceSetup, _ body: (any HSRWasmInstance) throws -> Result
  ) throws -> Result {
    let engine = Engine(configuration: EngineConfiguration(fuelMetering: true))
    let store = Store(engine: engine)
    store.fuel = Fuel(remaining: setup.fuel)
    store.resourceLimiter = HSRWasmKitResourceLimiter(memoryBytes: setup.memoryBytes)
    // Standard input is an empty pipe: a read sees its end at once.
    let input = Pipe()
    try input.fileHandleForWriting.close()
    let output = (setup.output ?? FileHandle.nullDevice).fileDescriptor
    let preopens: [WASIBridgeToHost.Preopen] = setup.workFolder.map {
      [.init(guestPath: "/work", hostPath: $0.standardizedFileURL.path(percentEncoded: false))]
    } ?? []
    let wasi = try WASIBridgeToHost(
      args: setup.arguments, environment: [:], preopens: preopens,
      stdin: input.fileHandleForReading.fileDescriptor, stdout: output, stderr: output)
    return try wasi.runAndClose { wasi in
      var imports = Imports()
      wasi.link(to: &imports, store: store)
      if let hostCall = setup.hostCall {
        imports.define(
          module: "hsr", name: "call",
          Function(store: store, parameters: [.i32, .i32, .i32, .i32], results: [.i32]) { caller, arguments in
            let memory = caller.instance?.exports[memory: "memory"].map(HSRWasmKitMemory.init)
            return [.i32(try hostCall.handle(arguments.map(\.i32), memory: memory))]
          })
      }
      let instance = try module.instantiate(store: store, imports: imports)
      return try body(HSRWasmKitInstance(instance: instance, wasi: wasi))
    }
  }
}
#endif
#endif
