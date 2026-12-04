import Crypto
import Foundation
import HarmonyCore
import Logging

/// harmonyd's own copy of the App packages devices download
/// (PLUGIN_ARCHITECTURE.md, Every device holds only its installed Apps),
/// kept on local disk by SHA-256 so each package is fetched from the file
/// store at most once.
///
/// A package is `<directory>/<sha256>.hsr`. A hash not held yet is fetched
/// from the file store once, however many requests ask for it at the same
/// time, and its bytes are checked against the hash before anyone reads them:
/// a stored object holding other bytes is refused, never cached or served.
/// The packages read longest ago are deleted past ``limit`` bytes.
public actor AppPackageCache {
  /// A held package, opened for reading.
  public struct Package: Sendable {
    /// The package's bytes; the reader closes it.
    public let handle: FileHandle
    public let size: Int64
  }

  public let directory: URL
  /// The most bytes of packages held.
  public let limit: Int64
  private let store: any FileStore
  private static let logger = Logger(label: "harmony.app-packages")

  /// Requests waiting for a hash that another request is fetching.
  private var waiting: [String: [CheckedContinuation<Void, Never>]] = [:]
  /// Hashes whose stored object held other bytes, with the hash it had.
  private var refused: [String: String] = [:]
  /// How many packages were fetched from the file store, for the log.
  public private(set) var fetches = 0

  /// - Parameters:
  ///   - directory: Where packages are kept, created when missing.
  ///   - store: The file store packages are fetched from.
  ///   - limit: The most bytes of packages kept.
  public init(directory: URL, store: any FileStore, limit: Int64) {
    self.directory = directory
    self.store = store
    self.limit = limit
  }

  /// The package whose bytes hash to `sha256`, stored under `key`: from
  /// disk, or fetched once from the file store.
  ///
  /// - Throws: ``AppPackageCacheError/notStored(_:)`` when the file store has
  ///   no object under `key`, ``AppPackageCacheError/otherBytes(expected:found:)``
  ///   when it holds other bytes, ``AppPackageCacheError/storage(_:)`` when the
  ///   file store cannot be reached.
  public func package(sha256: String, key: FileKey) async throws -> Package {
    guard AppPackageHash.isValid(sha256) else { throw AppPackageCacheError.notStored(key.text) }
    while true {
      if let held = try open(sha256) { return held }
      if let found = refused[sha256] { throw AppPackageCacheError.otherBytes(expected: sha256, found: found) }
      if waiting[sha256] != nil {
        await withCheckedContinuation { waiting[sha256, default: []].append($0) }
        continue
      }
      waiting[sha256] = []
      defer {
        for waiter in waiting.removeValue(forKey: sha256) ?? [] { waiter.resume() }
      }
      try await fetch(sha256, key)
    }
  }

  /// Deletes the held copy of `sha256`, if any: called once no row names
  /// the package (``AppPackageReleaser``).
  ///
  /// - Throws: When the file is there and cannot be deleted.
  public func remove(sha256: String) throws {
    guard AppPackageHash.isValid(sha256) else { return }
    let path = file(sha256).path(percentEncoded: false)
    guard FileManager.default.fileExists(atPath: path) else { return }
    try FileManager.default.removeItem(atPath: path)
  }

  /// Opens the held package `sha256` and marks it read now; nil when none
  /// is held.
  private func open(_ sha256: String) throws -> Package? {
    let file = self.file(sha256)
    let path = file.path(percentEncoded: false)
    guard FileManager.default.fileExists(atPath: path) else { return nil }
    let size = (try FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
    try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: path)
    return Package(handle: try FileHandle(forReadingFrom: file), size: size)
  }

  /// Fetches `key` into the cache as `sha256`, checking its bytes.
  private func fetch(_ sha256: String, _ key: FileKey) async throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let arriving = directory.appending(path: ".\(sha256).\(UUID().uuidString).arriving", directoryHint: .notDirectory)
    let copied: (size: Int64, sha256: String)
    do { copied = try await copy(key, to: arriving) } catch {
      discard(arriving)
      throw error
    }
    guard copied.sha256 == sha256 else {
      discard(arriving)
      refused[sha256] = copied.sha256
      Self.logger.error("stored app package holds other bytes", metadata: [
        "key": "\(key.text)", "expected": "\(sha256)", "found": "\(copied.sha256)",
      ])
      throw AppPackageCacheError.otherBytes(expected: sha256, found: copied.sha256)
    }
    if FileManager.default.fileExists(atPath: file(sha256).path(percentEncoded: false)) {
      discard(arriving)
    } else {
      try FileManager.default.moveItem(at: arriving, to: file(sha256))
    }
    fetches += 1
    Self.logger.info("app package fetched", metadata: ["key": "\(key.text)", "bytes": "\(copied.size)"])
    trim(keeping: sha256)
  }

  /// Copies the object under `key` into `file`, answering its size and hash.
  private func copy(_ key: FileKey, to file: URL) async throws -> (size: Int64, sha256: String) {
    guard FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil) else {
      throw AppPackageCacheError.storage("could not create \(file.lastPathComponent) in the package cache")
    }
    let handle = try FileHandle(forWritingTo: file)
    defer {
      do { try handle.close() } catch {
        Self.logger.warning("arriving package not closed", metadata: ["error": "\(error)"])
      }
    }
    let chunks: AsyncThrowingStream<Data, any Error>
    do { chunks = try await store.get(key) } catch FileStoreError.notFound {
      throw AppPackageCacheError.notStored(key.text)
    } catch let error as CancellationError {
      throw error
    } catch {
      throw AppPackageCacheError.storage("fetching \(key.text): \(error)")
    }
    var hasher = SHA256()
    var size: Int64 = 0
    do {
      for try await chunk in chunks {
        hasher.update(data: chunk)
        try handle.write(contentsOf: chunk)
        size += Int64(chunk.count)
      }
      try handle.synchronize()
    } catch let error as CancellationError {
      throw error
    } catch {
      throw AppPackageCacheError.storage("copying \(key.text): \(error)")
    }
    return (size, AppPackageHash.hex(hasher.finalize()))
  }

  /// Deletes the packages read longest ago, past ``limit``, never `kept`.
  private func trim(keeping kept: String) {
    let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
    let files: [(url: URL, size: Int64, read: Date)]
    do {
      files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        .filter { $0.pathExtension == "hsr" && !$0.lastPathComponent.hasPrefix(".") }
        .map { url in
          let values = try url.resourceValues(forKeys: Set(keys))
          return (url, Int64(values.fileSize ?? 0), values.contentModificationDate ?? .distantPast)
        }
    } catch {
      Self.logger.warning("package cache unreadable", metadata: ["error": "\(error)"])
      return
    }
    var total = files.reduce(0) { $0 + $1.size }
    for file in files.sorted(by: { $0.read < $1.read }) where total > limit && file.url != self.file(kept) {
      do {
        try FileManager.default.removeItem(at: file.url)
        total -= file.size
      } catch {
        Self.logger.warning(
          "cached package not removed", metadata: ["file": "\(file.url.lastPathComponent)", "error": "\(error)"])
      }
    }
  }

  private func discard(_ url: URL) {
    do { try FileManager.default.removeItem(at: url) } catch {
      Self.logger.warning("arriving package not removed", metadata: ["file": "\(url.lastPathComponent)", "error": "\(error)"])
    }
  }

  private func file(_ sha256: String) -> URL {
    directory.appending(path: "\(sha256).hsr", directoryHint: .notDirectory)
  }
}

/// Why a package could not be served.
public enum AppPackageCacheError: Error, Equatable, CustomStringConvertible {
  /// The caller's account has no App version with that hash, or the file
  /// store has no object for it.
  case notStored(String)
  /// The stored object holds other bytes than the hash names.
  case otherBytes(expected: String, found: String)
  /// The file store could not be reached or read.
  case storage(String)

  public var description: String {
    switch self {
    case .notStored(let what): "No App package is stored for \(what)."
    case .otherBytes(let expected, let found): "The stored App package hashes to \(found), not \(expected)."
    case .storage(let reason): "Harmony storage is unavailable: \(reason)"
    }
  }
}
