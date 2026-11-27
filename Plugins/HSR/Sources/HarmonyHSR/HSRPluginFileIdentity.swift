#if os(macOS) || os(Linux)
import Foundation

/// What tells one version of an App's `.hsr` file from the next: its size and
/// modification time. An install or update writes a new file and changes
/// them, so a module parsed from the old file is never run for the new one.
public struct HSRPluginFileIdentity: Hashable, Sendable {
  public let size: Int
  public let modified: Date

  /// Reads `file`'s size and modification time.
  ///
  /// - Throws: the file system's error when they cannot be read, or
  ///   ``HSRPluginFileIdentityError/unreadable(_:)`` when it answers neither.
  public init(_ file: URL) throws {
    let values = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
    guard let size = values.fileSize, let modified = values.contentModificationDate else {
      throw HSRPluginFileIdentityError.unreadable(file.path(percentEncoded: false))
    }
    self.size = size
    self.modified = modified
  }
}
#endif
