import Foundation

extension FileManager {
  /// Deletes the item at `url` when there is one. A missing item is the
  /// expected case of "already gone"; any other failure to delete it throws.
  func removeItemIfPresent(at url: URL) throws {
    guard fileExists(atPath: url.path) else { return }
    try removeItem(at: url)
  }

  /// The items directly in the folder at `url`, or none when there is no such
  /// folder. Any other failure to list it throws.
  func contentsOfDirectoryIfPresent(at url: URL) throws -> [URL] {
    guard fileExists(atPath: url.path) else { return [] }
    return try contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
  }
}
