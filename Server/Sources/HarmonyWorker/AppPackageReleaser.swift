import HarmonyCore
import Logging

/// Deletes App packages no row names any more (PLUGIN_ARCHITECTURE.md,
/// Serving packages): the package and its icon from the file store, and
/// harmonyd's cached copy.
///
/// It is given only packages the publishing transaction found unreferenced
/// (``AppCatalogAnswer/unreferenced``). A package a row stops naming is never
/// named again: a version can only be made current while its row is kept,
/// and an App added from the catalog takes the catalog's current package.
/// Only keys named by the package's hash (`apps/<app>/<sha256>.hsr`, `.png`)
/// are deleted; a key named by a version, written before packages were
/// named by their hash, may hold another hash's bytes and is left.
public struct AppPackageReleaser: Sendable {
  private let store: any FileStore
  private let cache: AppPackageCache
  private static let logger = Logger(label: "harmony.app-packages")

  public init(store: any FileStore, cache: AppPackageCache) {
    self.store = store
    self.cache = cache
  }

  /// Deletes each of `packages`; a failure is logged with its error and the
  /// rest still go.
  public func release(_ packages: [UnreferencedAppPackage]) async {
    for package in packages {
      do {
        if package.file == AppPublication.fileKey(app: package.app, sha256: package.sha256) {
          try await store.delete(try FileKey(package.file))
          try await store.delete(try FileKey(AppPublication.iconKey(app: package.app, sha256: package.sha256)))
        }
        try await cache.remove(sha256: package.sha256)
        Self.logger.info("unreferenced app package deleted", metadata: ["app": "\(package.app)", "file": "\(package.file)"])
      } catch {
        Self.logger.error(
          "unreferenced app package not deleted",
          metadata: ["app": "\(package.app)", "file": "\(package.file)", "error": "\(error)"])
      }
    }
  }
}
