#if os(macOS) || os(Linux)
import Foundation

extension HSRFileSystem {
  /// Reads a bounded regular file for a native host transfer, applying the
  /// same Work-folder containment rules as the script's file operations.
  public func transferInput(_ path: String, limit: Int) throws -> Data {
    let file = try url(path)
    let attributes = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard attributes.isRegularFile == true else { throw HSRFileError.notFile(path) }
    guard limit > 0, limit < Int.max, let size = attributes.fileSize, size <= limit else {
      throw CocoaError(.fileReadTooLarge)
    }
    let handle = try FileHandle(forReadingFrom: file)
    let data: Data
    do { data = try handle.read(upToCount: limit + 1) ?? Data() }
    catch {
      try handle.close()
      throw error
    }
    try handle.close()
    guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
    return data
  }

  /// Writes binary transfer data inside the Work folder without following
  /// a destination symlink when replacing an existing file.
  public func writeTransfer(_ data: Data, to path: String) throws {
    let file = try url(path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try revalidate(file)
    try data.write(to: file, options: .atomic)
  }
}
#endif
