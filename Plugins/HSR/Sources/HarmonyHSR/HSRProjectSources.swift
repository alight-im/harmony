#if os(macOS) || os(Linux)
import Foundation
import HSRScriptInterfaceExtraction
#if os(macOS)
import Darwin
#else
import Glibc
#endif

/// Read a flat, bounded set of Swift files. Every component under the Work
/// root is opened relative to its parent descriptor without following links.
/// A path replaced after enumeration cannot redirect the compiler elsewhere.
enum HSRProjectSources {
  static let maximumBytes = 128 * 1024
  private static let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK

  static func read(in workFolder: URL) throws -> [(String, String)] {
    let root = workFolder.standardizedFileURL.resolvingSymlinksInPath()
    let rootDescriptor = open(root.path(percentEncoded: false), flags | O_DIRECTORY)
    guard rootDescriptor >= 0 else { throw HSRFileError.invalidPath("Work folder") }
    defer { _ = close(rootDescriptor) }
    guard let workflows = try directory("Workflows", in: rootDescriptor) else { return [] }
    defer { _ = close(workflows) }
    guard let folder = try directory("HSR", in: workflows) else { return [] }
    defer { _ = close(folder) }
    let folderURL = root.appending(path: "Workflows/HSR", directoryHint: .isDirectory)
    guard let contents = FileManager.default.enumerator(
      at: folderURL, includingPropertiesForKeys: [], options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])
    else { throw HSRFileError.invalidPath("Workflows/HSR") }
    var names = [String]()
    for (index, item) in contents.enumerated() {
      guard index < 256 else { throw failure("Keep at most 256 entries in this folder.") }
      guard let url = item as? URL, url.pathExtension == "swift" else { continue }
      guard names.count < 32 else { throw failure("Keep at most 32 Swift files in this folder.") }
      names.append(url.lastPathComponent)
    }
    var remaining = maximumBytes
    return try names.sorted().map { name in
      let file = openat(folder, name, flags)
      guard file >= 0 else { throw failure("Use a readable Swift file without symbolic links.", file: name) }
      let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
      defer { _ = close(file) }
      var metadata = stat()
      guard fstat(file, &metadata) == 0, (metadata.st_mode & S_IFMT) == S_IFREG else {
        throw failure("Use a regular Swift file.", file: name)
      }
      let data = try handle.read(upToCount: remaining + 1) ?? Data()
      guard data.count <= remaining, metadata.st_size == data.count else {
        throw failure("Keep the Swift files under 128 KiB combined and retry after saving.", file: name)
      }
      guard let text = String(data: data, encoding: .utf8) else {
        throw failure("Save this Swift file as UTF-8.", file: name)
      }
      remaining -= data.count
      return (name, text)
    }
  }

  private static func directory(_ name: String, in parent: Int32) throws -> Int32? {
    let descriptor = openat(parent, name, flags | O_DIRECTORY)
    if descriptor >= 0 { return descriptor }
    guard errno == ENOENT else { throw failure("Use a readable directory without symbolic links.", file: name) }
    return nil
  }

  private static func failure(_ reason: String, file: String = "the project files") -> ProjectExtensionError {
    ProjectExtensionError(file: file, reason: reason)
  }
}
#endif
