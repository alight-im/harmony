import Foundation
import HarmonyCore
import Logging

/// Keeps a device's plugins folder equal to the account's enabled Apps at
/// their current version, as the server syncs them (`harmony-apps`,
/// PLUGIN_ARCHITECTURE.md, Every device holds only its installed Apps). The
/// apps and every tunnel agent run one.
///
/// A package is named by the SHA-256 of its bytes, and a device downloads a
/// hash only when it holds no package with that hash:
///
/// - An installed App's file is `<app>.hsr`, with its hash in `<app>.sha256`
///   beside it; the HSR runtime and the App UI read `<app>.hsr`.
/// - A package the device stops using (an App removed or disabled, or moved
///   to another version) is kept in `Packages/<sha256>.hsr`, the most recently
///   put aside first, up to ``keptLimit`` bytes. Installing that hash again
///   moves it back instead of downloading it.
/// - Only a listing the server has confirmed (`isSynced`) takes Apps away.
///   The replica's own value before that, such as one still syncing or just
///   rebuilt, may lack Apps the account has; it only ever installs.
/// - One listing is applied at a time; a newer one that arrives meanwhile
///   is applied after it, so two callers never fetch the same package.
/// - A hash whose download failed is tried again after ``retryDelay``, or at
///   once by ``retry()``, never on every new listing.
public actor AppFolder {
  /// Where one App stands on this device.
  public enum State: Equatable, Sendable {
    /// The current version is downloading.
    case downloading(version: String)
    /// The current version is on this device.
    case ready(version: String)
    /// The last install failed, with why.
    case failed(String)
  }

  /// Fetches the package of an App (its id) with a hash (lowercase hex).
  public typealias Download = @Sendable (_ app: String, _ sha256: String) async throws -> Data

  /// The most bytes of packages kept for later in `Packages`.
  public static let keptLimit: Int64 = 512 << 20
  /// How long a hash whose download failed waits before a new listing tries
  /// it again.
  public static let retryDelay = Duration.seconds(600)

  public let directory: URL
  private let download: Download
  private let changed: @Sendable (String, State?) async -> Void
  private let clock = ContinuousClock()
  private static let logger = Logger(label: "harmony.apps.folder")

  /// The newest listing not applied yet, and whether the server confirmed it.
  private var pending: (listings: [AppListing], synced: Bool)?
  /// The last listing applied, for ``retry()``.
  private var last: (listings: [AppListing], synced: Bool)?
  /// Whether a listing is being applied now.
  private var applying = false
  /// When each hash last failed to download.
  private var failures: [String: ContinuousClock.Instant] = [:]

  /// - Parameters:
  ///   - directory: The plugins folder.
  ///   - files: Downloads the `.hsr` files.
  ///   - changed: Told each App's new state, nil when its files were removed.
  public init(
    directory: URL = AppFolder.defaultDirectory, files: FileTransfer,
    changed: @escaping @Sendable (String, State?) async -> Void = { _, _ in }
  ) {
    self.init(
      directory: directory, download: { app, sha256 in try await files.appPackage(app: app, sha256: sha256) },
      changed: changed)
  }

  /// - Parameters:
  ///   - directory: The plugins folder.
  ///   - download: Fetches a package by App and hash.
  ///   - changed: Told each App's new state, nil when its files were removed.
  public init(
    directory: URL = AppFolder.defaultDirectory, download: @escaping Download,
    changed: @escaping @Sendable (String, State?) async -> Void = { _, _ in }
  ) {
    self.directory = directory
    self.download = download
    self.changed = changed
  }

  /// `~/.harmony/plugins`, which the tunnel's HSR runtime reads; on iOS, the
  /// app's Application Support `plugins` folder (the container root is read-only).
  public static var defaultDirectory: URL {
    #if os(iOS)
      return URL.applicationSupportDirectory.appending(path: "plugins", directoryHint: .isDirectory)
    #else
      return URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
        .appending(path: ".harmony/plugins", directoryHint: .isDirectory)
    #endif
  }

  /// The `.hsr` file of `app` in `directory`.
  public static func file(of app: String, in directory: URL = defaultDirectory) -> URL {
    directory.appending(path: "\(app).hsr", directoryHint: .notDirectory)
  }

  /// Follows the account's Apps on `connection` until cancelled.
  public func follow(_ connection: HarmonyConnection) async {
    do {
      for try await snapshot in connection.apps() { await sync(snapshot.value, synced: snapshot.isSynced) }
    } catch is CancellationError {
      Self.logger.info("apps folder stopped: cancelled")
    } catch {
      Self.logger.warning("apps folder ended", metadata: ["error": "\(error)"])
    }
  }

  /// Brings the folder in line with `listings`: installs each enabled App's
  /// current version it lacks and, when the server confirmed the listing
  /// (`synced`), puts the packages of the other Apps aside.
  ///
  /// While another call is applying a listing, this one leaves `listings`
  /// for it to apply next and returns.
  public func sync(_ listings: [AppListing], synced: Bool) async {
    pending = (listings, synced)
    guard !applying else { return }
    applying = true
    defer { applying = false }
    while let next = pending {
      pending = nil
      last = next
      await apply(next.listings, synced: next.synced)
    }
  }

  /// Applies the last listing again, downloading failed packages at once.
  public func retry() async {
    failures.removeAll()
    guard let last else { return }
    await sync(last.listings, synced: last.synced)
  }

  private func apply(_ listings: [AppListing], synced: Bool) async {
    let enabled = listings.filter { $0.installed && $0.enabled }
    do {
      try FileManager.default.createDirectory(at: keptDirectory, withIntermediateDirectories: true)
    } catch {
      Self.logger.error("apps folder unavailable", metadata: ["error": "\(error)"])
      for app in enabled { await changed(app.app, .failed("The Apps folder is unavailable: \(error)")) }
      return
    }
    if synced { await setAside(except: Set(enabled.map(\.app))) }
    for app in enabled {
      do {
        try Task.checkCancellation()
        try await install(app)
      } catch is CancellationError {
        await changed(app.app, .failed("Installing \(app.details.name) was cancelled."))
        Self.logger.info("app install cancelled", metadata: ["app": "\(app.app)"])
        return
      } catch {
        await changed(app.app, .failed("Couldn't install \(app.details.name) \(app.version): \(error)"))
        Self.logger.warning("app install failed", metadata: ["app": "\(app.app)", "error": "\(error)"])
      }
    }
    trimKept()
  }

  /// Installs `app`'s current package: already installed, back from the
  /// kept packages, or downloaded, in that order.
  private func install(_ app: AppListing) async throws {
    let installed = Self.file(of: app.app, in: directory)
    if heldHash(of: app.app) == app.sha256, exists(installed) {
      await changed(app.app, .ready(version: app.version))
      return
    }
    let kept = keptFile(app.sha256)
    if exists(kept) {
      // Checked again: a kept file is not read until it is installed.
      let found = try AppPackageHash.of(file: kept)
      guard found == app.sha256 else {
        try FileManager.default.removeItem(at: kept)
        throw AppFolderError.hashMismatch(expected: app.sha256, found: found)
      }
      try replaceInstalled(of: app.app, with: kept)
      Self.logger.info("app installed from kept package", metadata: ["app": "\(app.app)", "version": "\(app.version)"])
    } else {
      if let failed = failures[app.sha256], failed.duration(to: clock.now) < Self.retryDelay { return }
      await changed(app.app, .downloading(version: app.version))
      let data: Data
      do {
        data = try await download(app.app, app.sha256)
        let found = AppPackageHash.of(data)
        guard found == app.sha256 else { throw AppFolderError.hashMismatch(expected: app.sha256, found: found) }
      } catch let error as CancellationError {
        throw error
      } catch {
        failures[app.sha256] = clock.now
        throw error
      }
      let arriving = directory.appending(path: ".\(app.sha256).arriving", directoryHint: .notDirectory)
      try data.write(to: arriving, options: .atomic)
      try replaceInstalled(of: app.app, with: arriving)
      Self.logger.info(
        "app installed", metadata: ["app": "\(app.app)", "version": "\(app.version)", "bytes": "\(data.count)"])
    }
    try Data(app.sha256.utf8).write(to: hashFile(of: app.app), options: .atomic)
    failures[app.sha256] = nil
    await changed(app.app, .ready(version: app.version))
  }

  /// Makes `source` the installed file of `app`, putting the package it
  /// replaces aside.
  private func replaceInstalled(of app: String, with source: URL) throws {
    setAside(app)
    try FileManager.default.moveItem(at: source, to: Self.file(of: app, in: directory))
  }

  /// Puts aside the packages of every App not in `kept`.
  private func setAside(except kept: Set<String>) async {
    let entries: [URL]
    do {
      entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    } catch {
      Self.logger.warning("apps folder unreadable", metadata: ["error": "\(error)"])
      return
    }
    let apps = Set(entries.filter { $0.pathExtension == "hsr" }.map { $0.deletingPathExtension().lastPathComponent })
    for app in apps.subtracting(kept) {
      setAside(app)
      await changed(app, nil)
    }
  }

  /// Moves `app`'s installed package into the kept packages under its hash,
  /// and removes its hash file; a package of unknown hash is deleted.
  private func setAside(_ app: String) {
    let installed = Self.file(of: app, in: directory)
    let hash = heldHash(of: app)
    do {
      if exists(installed) {
        if let hash, AppPackageHash.isValid(hash), !exists(keptFile(hash)) {
          try FileManager.default.moveItem(at: installed, to: keptFile(hash))
          // When it was put aside orders the kept packages for trimming.
          try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: keptFile(hash).path(percentEncoded: false))
        } else {
          try FileManager.default.removeItem(at: installed)
        }
      }
      if exists(hashFile(of: app)) { try FileManager.default.removeItem(at: hashFile(of: app)) }
    } catch {
      Self.logger.warning("app package not put aside", metadata: ["app": "\(app)", "error": "\(error)"])
    }
  }

  /// Deletes the kept packages put aside longest ago, past ``keptLimit``.
  private func trimKept() {
    let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
    let files: [(url: URL, size: Int64, used: Date)]
    do {
      files = try FileManager.default.contentsOfDirectory(at: keptDirectory, includingPropertiesForKeys: keys)
        .filter { $0.pathExtension == "hsr" }
        .map { url in
          let values = try url.resourceValues(forKeys: Set(keys))
          return (url, Int64(values.fileSize ?? 0), values.contentModificationDate ?? .distantPast)
        }
    } catch {
      Self.logger.warning("kept packages unreadable", metadata: ["error": "\(error)"])
      return
    }
    var total = files.reduce(0) { $0 + $1.size }
    for file in files.sorted(by: { $0.used < $1.used }) where total > Self.keptLimit {
      do {
        try FileManager.default.removeItem(at: file.url)
        total -= file.size
      } catch {
        Self.logger.warning(
          "kept package not removed", metadata: ["file": "\(file.url.lastPathComponent)", "error": "\(error)"])
      }
    }
  }

  private var keptDirectory: URL { directory.appending(path: "Packages", directoryHint: .isDirectory) }

  private func keptFile(_ sha256: String) -> URL {
    keptDirectory.appending(path: "\(sha256).hsr", directoryHint: .notDirectory)
  }

  private func hashFile(of app: String) -> URL {
    directory.appending(path: "\(app).sha256", directoryHint: .notDirectory)
  }

  private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  /// The hash of the `.hsr` the folder holds for `app`, or nil when it holds none.
  private func heldHash(of app: String) -> String? {
    let url = hashFile(of: app)
    guard exists(url) else { return nil }
    do {
      return String(decoding: try Data(contentsOf: url), as: UTF8.self)
    } catch {
      Self.logger.warning("app hash unreadable", metadata: ["app": "\(app)", "error": "\(error)"])
      return nil
    }
  }
}

/// Why a downloaded `.hsr` was refused.
public enum AppFolderError: Error, CustomStringConvertible {
  case hashMismatch(expected: String, found: String)

  public var description: String {
    switch self {
    case .hashMismatch(let expected, let found): "The file's SHA-256 is \(found), not \(expected)."
    }
  }
}
