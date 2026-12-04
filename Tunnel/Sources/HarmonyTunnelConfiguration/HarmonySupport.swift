import Foundation

/// Where Harmony keeps per-user data files.
///
/// The tunnel runs on macOS, Linux and Windows, each with its own place for
/// an application's per-user data.
public enum HarmonySupport {
  /// `~/Library/Application Support` on Darwin, `%LOCALAPPDATA%` on
  /// Windows, `$XDG_DATA_HOME` or `~/.local/share` elsewhere.
  public static var directory: URL {
    #if canImport(Darwin)
      return URL.applicationSupportDirectory
    #elseif os(Windows)
      if let local = ProcessInfo.processInfo.environment["LOCALAPPDATA"], !local.isEmpty {
        return URL(filePath: local, directoryHint: .isDirectory)
      }
      return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? URL.homeDirectory
    #else
      if let data = ProcessInfo.processInfo.environment["XDG_DATA_HOME"], !data.isEmpty {
        return URL(filePath: data, directoryHint: .isDirectory)
      }
      return URL.homeDirectory.appending(path: ".local/share", directoryHint: .isDirectory)
    #endif
  }

  /// Harmony's own folder in ``directory``.
  public static var harmony: URL { directory.appending(path: "Harmony", directoryHint: .isDirectory) }
}
