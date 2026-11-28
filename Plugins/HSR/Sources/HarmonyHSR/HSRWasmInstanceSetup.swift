#if os(macOS) || os(Linux)
import Foundation

/// What one instance of a module gets: its WASI context, its limits and the
/// handler of its `hsr.call` import (PLUGIN_ARCHITECTURE.md, HSR and Work).
///
/// It is not `Sendable`: the handler runs on the thread that runs the
/// instance, inside the WebAssembly call.
struct HSRWasmInstanceSetup {
  /// The WASI arguments, starting with the program's name.
  var arguments: [String]
  /// The one host folder preopened as `/work`, or nil for none.
  var workFolder: URL?
  /// Where standard output and standard error go; nil discards them.
  /// Standard input is always empty, and no environment variable is set.
  var output: FileHandle?
  /// The instruction budget.
  var fuel: UInt64
  /// The most the module's memory may grow to.
  var memoryBytes: Int
  /// Stops the run where the engine can see it: at an `hsr.call`, and in
  /// Wasmtime also inside running code.
  var cancellation: HSRCancellationToken
  /// Answers the module's `hsr.call` imports; nil links none.
  var hostCall: HSRWasmHostCall?
}
#endif
