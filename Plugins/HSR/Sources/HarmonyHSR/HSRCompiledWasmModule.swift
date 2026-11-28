#if os(macOS) || os(Linux)
import Foundation

/// A module one ``HSRWasmEngine`` has compiled or parsed, ready to be
/// instantiated any number of times (PLUGIN_ARCHITECTURE.md, Engines).
///
/// Every run gets a fresh instance with its own memory, fuel, WASI context
/// and `hsr.call` import; nothing is shared between runs but the compiled
/// code.
protocol HSRCompiledWasmModule: Sendable {
  /// The engine that compiled the module.
  var engine: HSRWasmEngine { get }

  /// Instantiates the module as `setup` describes, runs `body` with the
  /// instance on the calling thread, and releases the instance afterwards.
  ///
  /// - Throws: The engine's instantiation error, or what `body` throws. An
  ///   error the `hsr.call` handler threw (such as
  ///   ``HSRWasmError/cancelled``) surfaces as itself.
  func withInstance<Result>(
    _ setup: HSRWasmInstanceSetup, _ body: (any HSRWasmInstance) throws -> Result
  ) throws -> Result

  /// Keeps the module's running code interruptible until the calling task
  /// is cancelled: Wasmtime's code checks for a stop when its engine's epoch
  /// advances, so this advances it every few milliseconds. WasmKit needs
  /// nothing and returns at once.
  func keepInterruptible() async

  /// A faster build of the same module when one became available since
  /// this one was made: Wasmtime's Cranelift build, from the disk cache, in
  /// place of WasmKit's. Nil when there is none, or nothing better exists.
  func optimizedBuild() -> (any HSRCompiledWasmModule)?
}
#endif
