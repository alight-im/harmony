import Crypto
import Foundation
import HarmonyCore
import Logging

/// Keeps a device's plugins folder equal to the account's enabled Apps at
/// their current version, as the server syncs them (`harmony-apps`,
/// PLUGIN_ARCHITECTURE.md, Every device holds only its installed Apps). The apps and every
/// tunnel agent run one.
///
/// An App's file is `<app>.hsr`, with the SHA-256 of the bytes it holds in
/// `<app>.sha256` beside it. A file the device lacks or holds at another
/// hash is downloaded, checked against the row's `sha256` and installed; the
/// files of Apps that are not enabled are deleted.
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

  public let directory: URL
  private let files: FileTransfer
  private let changed: @Sendable (String, State?) async -> Void
  private static let logger = Logger(label: "harmony.apps.folder")

  /// - Parameters:
  ///   - directory: The plugins folder.
  ///   - files: Downloads the `.hsr` files.
  ///   - changed: Told each App's new state, nil when its files were removed.
  public init(
    directory: URL = AppFolder.defaultDirectory, files: FileTransfer,
    changed: @escaping @Sendable (String, State?) async -> Void = { _, _ in }
  ) {
    self.directory = directory
    self.files = files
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
      for try await listings in connection.apps().values { await sync(listings) }
    } catch is CancellationError {
      Self.logger.info("apps folder stopped: cancelled")
    } catch {
      Self.logger.warning("apps folder ended", metadata: ["error": "\(error)"])
    }
  }

  /// Brings the folder in line with `listings`: installs each enabled App's
  /// current version it lacks and deletes the files of the rest.
  public func sync(_ listings: [AppListing]) async {
    let enabled = listings.filter { $0.installed && $0.enabled }
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      Self.logger.error("apps folder unavailable", metadata: ["error": "\(error)"])
      for app in enabled { await changed(app.app, .failed("The Apps folder is unavailable: \(error)")) }
      return
    }
    await removeAll(except: Set(enabled.map(\.app)))
    for app in enabled {
      if heldHash(of: app.app) == app.sha256,
        FileManager.default.fileExists(atPath: Self.file(of: app.app, in: directory).path(percentEncoded: false))
      {
        await changed(app.app, .ready(version: app.version))
        continue
      }
      await changed(app.app, .downloading(version: app.version))
      do {
        let data = try await files.appPackage(app: app.app, version: app.version)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == app.sha256 else { throw AppFolderError.hashMismatch(expected: app.sha256, found: hash) }
        try data.write(to: Self.file(of: app.app, in: directory), options: .atomic)
        try Data(hash.utf8).write(to: hashFile(of: app.app), options: .atomic)
        await changed(app.app, .ready(version: app.version))
        Self.logger.info(
          "app installed", metadata: ["app": "\(app.app)", "version": "\(app.version)", "bytes": "\(data.count)"])
      } catch is CancellationError {
        await changed(app.app, .failed("Installing \(app.details.name) was cancelled."))
        Self.logger.info("app install cancelled", metadata: ["app": "\(app.app)"])
        return
      } catch {
        await changed(app.app, .failed("Couldn't install \(app.details.name) \(app.version): \(error)"))
        Self.logger.warning("app install failed", metadata: ["app": "\(app.app)", "error": "\(error)"])
      }
    }
  }

  private func hashFile(of app: String) -> URL {
    directory.appending(path: "\(app).sha256", directoryHint: .notDirectory)
  }

  /// The hash of the `.hsr` the folder holds for `app`, or nil when it holds none.
  private func heldHash(of app: String) -> String? {
    let url = hashFile(of: app)
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
    do {
      return String(decoding: try Data(contentsOf: url), as: UTF8.self)
    } catch {
      Self.logger.warning("app hash unreadable", metadata: ["app": "\(app)", "error": "\(error)"])
      return nil
    }
  }

  /// Deletes the files of Apps not in `kept`.
  private func removeAll(except kept: Set<String>) async {
    let entries: [URL]
    do {
      entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    } catch {
      Self.logger.warning("apps folder unreadable", metadata: ["error": "\(error)"])
      return
    }
    for entry in entries where ["hsr", "sha256"].contains(entry.pathExtension) {
      let app = entry.deletingPathExtension().lastPathComponent
      guard !kept.contains(app) else { continue }
      do {
        try FileManager.default.removeItem(at: entry)
        await changed(app, nil)
      } catch {
        Self.logger.warning("app file not removed", metadata: ["file": "\(entry.lastPathComponent)", "error": "\(error)"])
      }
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
