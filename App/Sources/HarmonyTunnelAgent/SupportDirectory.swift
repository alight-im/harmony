import Foundation

/// Where Harmony keeps per-user data files.
///
/// Foundation's `URL.applicationSupportDirectory` exists only on Darwin; the
/// tunnel agent also runs on Linux, where the equivalent is the XDG data
/// directory.
public enum HarmonySupport {
  /// `~/Library/Application Support` on Darwin, `$XDG_DATA_HOME` or
  /// `~/.local/share` elsewhere.
  public static var directory: URL {
    #if canImport(Darwin)
      URL.applicationSupportDirectory
    #else
      if let data = ProcessInfo.processInfo.environment["XDG_DATA_HOME"] {
        return URL(filePath: data, directoryHint: .isDirectory)
      }
      return URL(filePath: NSHomeDirectory()).appending(path: ".local/share", directoryHint: .isDirectory)
    #endif
  }
}
