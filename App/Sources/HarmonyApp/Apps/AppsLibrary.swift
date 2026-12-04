import Foundation
import HarmonyClient
import HarmonyCore
import Logging
import Observation

/// The account's Apps and the catalog's, for the Plugins pages, as the
/// server syncs them (`harmony-apps`, PLUGIN_ARCHITECTURE.md, The Plugins
/// page); changes go to the server, and the synced rows show their result.
@MainActor
@Observable
final class AppsLibrary {
  private static let logger = Logger(label: "harmony.apps")

  private(set) var plugins: [Plugin] = []
  private(set) var skills: [Skill] = []
  /// Why loading or the last change failed, shown on the page.
  private(set) var failure: String?
  @ObservationIgnored private var connection: HarmonyConnection?

  /// The installed plugins, in library order.
  var installedPlugins: [Plugin] { plugins.filter(\.isInstalled) }

  /// The plugins on `shelf`.
  func plugins(on shelf: PluginShelf) -> [Plugin] {
    plugins.filter { $0.shelves.contains(shelf) }
  }

  /// The installed skills.
  var installedSkills: [Skill] { skills.filter(\.isInstalled) }

  /// The skills this account wrote.
  var ownSkills: [Skill] { skills.filter(\.isOwn) }

  /// The plugin with `id`, as it is now.
  func plugin(_ id: Plugin.ID) -> Plugin? {
    plugins.first { $0.id == id }
  }

  /// The enabled Apps' `.hsr` files on this device.
  let downloads = AppDownloads()

  /// Follows the account's Apps until cancelled, keeping the enabled ones'
  /// files on this device (`files` nil only in previews).
  func follow(_ connection: HarmonyConnection, files: FileTransfer?) async {
    self.connection = connection
    do {
      for try await snapshot in connection.apps() {
        let listings = snapshot.value
        self.listings = listings
        showListings()
        failure = nil
        if let files {
          await loadIcons(of: listings, files: files)
          await downloads.sync(listings, synced: snapshot.isSynced, files: files)
        }
      }
    } catch is CancellationError {
      Self.logger.info("apps stopped: cancelled")
    } catch {
      failure = "Couldn't load Apps: \(explain(error))"
      Self.logger.warning("apps ended", metadata: ["error": "\(error)"])
    }
  }

  /// The Apps as the server last listed them.
  @ObservationIgnored private var listings: [AppListing] = []
  /// Downloaded icons by their file store key.
  @ObservationIgnored private var icons: [String: Data] = [:]

  /// Tries the failed icons and package downloads again at once.
  func retryDownloads(files: FileTransfer) async {
    async let icons: Void = loadIcons(of: listings, files: files)
    await downloads.retry(files: files)
    await icons
  }

  private func showListings() {
    plugins = listings.map { Plugin($0, icon: $0.details.icon.flatMap { icons[$0] }) }
  }

  /// Downloads the icons not loaded yet, showing each as it arrives; an App
  /// whose icon fails keeps the indigo box, and the failure is logged.
  private func loadIcons(of listings: [AppListing], files: FileTransfer) async {
    for key in Set(listings.compactMap(\.details.icon)) where icons[key] == nil {
      do {
        icons[key] = try await files.appIcon(key)
        showListings()
      } catch is CancellationError {
        Self.logger.info("app icons stopped: cancelled")
        return
      } catch {
        Self.logger.warning("app icon failed", metadata: ["icon": "\(key)", "error": "\(error)"])
      }
    }
  }

  /// Adds a catalog App to the account, enabled.
  func install(_ id: Plugin.ID) {
    change("add \(id)") { connection, at in try await connection.addApp(AppChange(app: id, at: at)) }
  }

  /// Enables or disables one of the account's Apps.
  func setEnabled(_ enabled: Bool, for id: Plugin.ID) {
    change(enabled ? "enable \(id)" : "disable \(id)") { connection, at in
      try await connection.enableApp(AppChange(app: id, enabled: enabled, at: at))
    }
  }

  /// Makes a kept version of an App current.
  func setVersion(_ version: String, for id: Plugin.ID) {
    change("switch \(id) to \(version)") { connection, at in
      try await connection.setAppVersion(AppChange(app: id, version: version, at: at))
    }
  }

  /// Removes an App from the account.
  func uninstall(_ id: Plugin.ID) {
    change("remove \(id)") { connection, at in try await connection.removeApp(AppChange(app: id, at: at)) }
  }

  /// Runs one change; the synced rows show its result, a failure shows on
  /// the page.
  private func change(_ what: String, _ operation: @escaping @MainActor (HarmonyConnection, Int64) async throws -> Void) {
    guard let connection else {
      failure = "Couldn't \(what): not connected yet."
      return
    }
    let at = Int64(Date().timeIntervalSince1970 * 1000)
    Task {
      do {
        try await operation(connection, at)
        failure = nil
      } catch {
        failure = "Couldn't \(what): \(explain(error))"
        Self.logger.warning("app change failed", metadata: ["change": "\(what)", "error": "\(error)"])
      }
    }
  }
}
