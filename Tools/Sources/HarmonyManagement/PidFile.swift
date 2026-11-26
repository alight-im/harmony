import Foundation

/// A file holding the pid of a running process.
public struct PidFile: Sendable {
  /// The file.
  public let url: URL

  /// Creates a pid file at `url`.
  public init(url: URL) {
    self.url = url
  }

  /// The recorded pid, or nil when the file is missing or holds no pid.
  ///
  /// - Throws: The error of reading a file that exists but cannot be read.
  public func read() throws -> Int32? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let text = try String(contentsOf: url, encoding: .utf8)
    guard let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0 else { return nil }
    return pid
  }

  /// Records `pid`.
  public func write(_ pid: Int32) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("\(pid)\n".utf8).write(to: url, options: .atomic)
  }

  /// Deletes the file if present.
  ///
  /// - Throws: The error of deleting a file that exists but cannot be deleted.
  public func remove() throws {
    try FileManager.default.removeItemIfPresent(at: url)
  }
}
