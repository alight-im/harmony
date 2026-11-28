#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import Foundation

/// Which of Wasmtime's compilers built a module (PLUGIN_ARCHITECTURE.md,
/// Engine).
enum HSRWasmtimeTier: Sendable, CustomStringConvertible {
  /// Winch, the baseline compiler: about 1.4 s for a script's 27 MB module
  /// on a quiet M1, so a new module runs at once on its code.
  case baseline
  /// Cranelift, the optimizing compiler: it runs in the background, on one
  /// thread, and its build is kept on disk for the module's later loads.
  case optimized

  var description: String {
    switch self {
    case .baseline: "Winch"
    case .optimized: "Cranelift"
    }
  }
}
#endif
#endif
