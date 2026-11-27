#if os(macOS) || os(Linux)
import Foundation

/// Why an App's `.hsr` file could not be told apart from another version.
public enum HSRPluginFileIdentityError: Error, Equatable, Sendable, LocalizedError {
  /// The file system answered no size or modification time for the file.
  case unreadable(String)

  public var errorDescription: String? {
    switch self {
    case .unreadable(let path): "Harmony could not read the size and modification time of \(path)."
    }
  }
}
#endif
