import Foundation

/// Harmony's own private folders on this computer: credentials, the
/// daemon's secret, the tunnel's device key and replicas (docs/CLI.md, Why
/// this is the only door).
///
/// A script sees its whole Work folder through WASI, not only through
/// `HSR.files`, so no check on paths inside the script can keep these out.
/// Instead a Work folder may never contain one of them: the host refuses to
/// run a script in such a folder.
public enum HSRPrivateFolders {
  /// The folders, as they are on this computer.
  public static var all: [URL] {
    // `NSHomeDirectory()` exists on every platform, unlike
    // `homeDirectoryForCurrentUser`.
    let home = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
    var folders = [home.appending(path: ".config/harmony", directoryHint: .isDirectory)]
    #if os(macOS)
      folders.append(home.appending(path: "Library/Application Support/Harmony", directoryHint: .isDirectory))
      folders.append(home.appending(path: "Library/Caches/Harmony", directoryHint: .isDirectory))
    #elseif os(Windows)
      if let appData = ProcessInfo.processInfo.environment["APPDATA"] {
        folders.append(URL(filePath: appData).appending(path: "Harmony", directoryHint: .isDirectory))
      }
    #else
      folders.append(home.appending(path: ".local/share/harmony", directoryHint: .isDirectory))
      folders.append(home.appending(path: ".cache/Harmony", directoryHint: .isDirectory))
    #endif
    return folders
  }

  /// The private folder `workFolder` is, or contains; nil when it holds none.
  public static func contained(in workFolder: URL) -> URL? {
    let work = path(of: workFolder)
    return all.first { folder in
      let privatePath = path(of: folder)
      return privatePath == work || privatePath.hasPrefix(work == "/" ? "/" : work + "/")
    }
  }

  private static func path(of url: URL) -> String {
    let path = url.standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false)
    return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
  }
}
