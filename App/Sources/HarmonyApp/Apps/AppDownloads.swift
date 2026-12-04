import Foundation
import HSRAppPackage
import HarmonyClient
import HarmonyCore
import Kten
import Observation

/// This device's copy of the account's enabled Apps, kept by the shared
/// ``AppFolder`` (PLUGIN_ARCHITECTURE.md, Every device holds only its installed Apps), with
/// each App's install state for the pages. The App's page, its HSR plugin and
/// its Helper all run from these files; the app carries no App.
@MainActor
@Observable
final class AppDownloads {
  typealias State = AppFolder.State

  private(set) var states: [String: State] = [:]
  @ObservationIgnored private var folder: AppFolder?

  /// Brings the folder in line with `listings`, downloading with `files`;
  /// only a listing the server confirmed (`synced`) takes Apps away.
  func sync(_ listings: [AppListing], synced: Bool, files: FileTransfer) async {
    await folder(files).sync(listings, synced: synced)
  }

  /// Tries the failed downloads again at once.
  func retry(files: FileTransfer) async {
    await folder(files).retry()
  }

  /// The one folder every sync of this model goes through, so two never
  /// download the same package.
  private func folder(_ files: FileTransfer) -> AppFolder {
    let folder = self.folder ?? AppFolder(files: files) { [weak self] app, state in
      await self?.set(state, for: app)
    }
    self.folder = folder
    return folder
  }

  private func set(_ state: State?, for app: String) { states[app] = state }

  /// The `.hsr` package of `app` on this device, read off the main actor.
  @concurrent
  nonisolated static func package(of app: String) async throws -> HSRAppPackage {
    let package = try KtenDecoder().decode(HSRAppPackage.self, from: Data(contentsOf: AppFolder.file(of: app)))
    try package.validate()
    return package
  }
}
