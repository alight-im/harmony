#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import Foundation

/// Which of Wasmtime's compilers built a module (PLUGIN_ARCHITECTURE.md,
/// Engines).
enum HSRWasmtimeTier: Sendable, CustomStringConvertible {
  /// Winch, the baseline compiler: about 1.4 s for a script's 27 MB module
  /// on an M1, code about half as fast as Cranelift's.
  case baseline
  /// Cranelift at its speed setting: about 4.5 s for the same module, so it
  /// runs in the background and its build is kept on disk.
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
