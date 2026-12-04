import Crypto
import Foundation
import Logging

/// The SHA-256 that names an App package (PLUGIN_ARCHITECTURE.md, Every
/// device holds only its installed Apps): 64 lowercase hex digits. A
/// package is fetched, kept and checked by this hash, so the same hash
/// always means the same bytes, on every device and on the server.
public enum AppPackageHash {
  private static let logger = Logger(label: "harmony.apps.hash")

  /// Whether `text` is a package hash: exactly 64 lowercase hex digits.
  public static func isValid(_ text: String) -> Bool {
    text.utf8.count == 64 && text.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
  }

  /// The hash of `data`.
  public static func of(_ data: Data) -> String {
    hex(SHA256.hash(data: data))
  }

  /// The lowercase hex of a finished SHA-256.
  public static func hex(_ digest: SHA256.Digest) -> String {
    digest.map { String(format: "%02x", $0) }.joined()
  }

  /// The hash of `file`'s bytes, read a megabyte at a time so a large
  /// package is never held in memory whole.
  ///
  /// - Throws: When the file cannot be opened or read.
  public static func of(file: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: file)
    defer {
      do { try handle.close() } catch {
        // Only reading: a failed close loses nothing the hash depends on.
        logger.warning("package file not closed", metadata: ["file": "\(file.lastPathComponent)", "error": "\(error)"])
      }
    }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
      hasher.update(data: chunk)
    }
    return hex(hasher.finalize())
  }

  /// The package file a server path names, `<sha256>.hsr`: its hash, or nil
  /// for any other name.
  public static func of(packageFileName name: String) -> String? {
    guard name.hasSuffix(".hsr") else { return nil }
    let hash = String(name.dropLast(4))
    return isValid(hash) ? hash : nil
  }
}

