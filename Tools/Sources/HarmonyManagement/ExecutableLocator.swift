import Foundation

/// Finds programs on `PATH`.
public enum ExecutableLocator {
  /// The file for `name`: itself when it contains a path separator, otherwise
  /// the first executable match in `path`.
  public static func find(
    _ name: String,
    path: String? = ProcessInfo.processInfo.environment["PATH"]
  ) -> URL? {
    let fileManager = FileManager.default
    if name.contains("/") || name.contains("\\") {
      return fileManager.isExecutableFile(atPath: name) ? URL(fileURLWithPath: name) : nil
    }
    #if os(Windows)
    let separator: Character = ";"
    let suffixes = ["", ".exe", ".cmd", ".bat"]
    #else
    let separator: Character = ":"
    let suffixes = [""]
    #endif
    for directory in (path ?? "").split(separator: separator) {
      for suffix in suffixes {
        let candidate = URL(fileURLWithPath: String(directory), isDirectory: true)
          .appending(path: name + suffix, directoryHint: .notDirectory)
        if fileManager.isExecutableFile(atPath: candidate.path) { return candidate }
      }
    }
    return nil
  }
}
