#if os(macOS) || os(Linux)
import Foundation

/// A failure while loading or invoking a prebuilt HSR WebAssembly module.
public enum HSRWasmError: Error, Equatable, Sendable, LocalizedError {
  case invalidModule
  case moduleTooLarge(Int)
  case missingExport(String)
  case invalidResult(String)
  case requestTooLarge(Int)
  case invalidAppPluginABI
  case cancelled
  case scriptFailed(UInt32, String)
  /// The script's run ended without an exit status (a trap, such as an
  /// uncaught error's `unreachable`): everything it printed, then why.
  case scriptCrashed(String)
  /// The Work folder holds one of Harmony's private folders.
  case privateFolder(String)

  public var errorDescription: String? {
    switch self {
    case .privateFolder(let path):
      "This Work folder contains Harmony's private data (\(path)), which a script must never see. Choose a folder inside it instead."
    case .invalidModule: "The HSR plugin is not a WebAssembly module."
    case .moduleTooLarge(let size): "The HSR plugin module is too large (\(size) bytes)."
    case .missingExport(let name): "The HSR plugin does not export \(name)."
    case .invalidResult(let name): "The HSR plugin export \(name) must return one i32 value."
    case .requestTooLarge(let size): "The App plugin request is too large (\(size) bytes)."
    case .invalidAppPluginABI: "The App HSR plugin does not implement ABI version 1."
    case .cancelled: "The HSR operation was cancelled."
    case .scriptFailed(let code, let output): "The WebAssembly script exited with status \(code).\n\(output)"
    case .scriptCrashed(let report): report
    }
  }
}
#endif
