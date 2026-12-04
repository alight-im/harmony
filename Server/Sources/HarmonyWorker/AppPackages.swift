import HarmonyCore
import KwiftDB

/// Answers `GET /apps/<app>/<sha256>.hsr` (PLUGIN_ARCHITECTURE.md, Every
/// device holds only its installed Apps): the package of one of the caller's
/// own App versions, named by its hash, from harmonyd's ``AppPackageCache``.
///
/// The hash is the whole address: an account gets a package only when one of
/// its `app_versions` rows holds that App at that hash, and the row's `file`
/// says where the bytes are stored. A version patched with other bytes has
/// another hash, so a hash always answers the same bytes or nothing.
public struct AppPackages: Sendable {
  private let database: Database
  private let cache: AppPackageCache

  public init(database: Database, cache: AppPackageCache) {
    self.database = database
    self.cache = cache
  }

  /// The package of `owner`'s App `app` whose bytes hash to `sha256`.
  ///
  /// - Throws: ``AppPackageCacheError/notStored(_:)`` when the account holds
  ///   no version of `app` with that hash, and what ``AppPackageCache``
  ///   throws.
  public func package(owner: String, app: String, sha256: String) async throws -> AppPackageCache.Package {
    guard AppPackageHash.isValid(sha256) else { throw AppPackageCacheError.notStored("\(app)/\(sha256)") }
    // An account keeps a handful of versions per App, read by its key prefix.
    let file = try await WorkerReads.read(database) { rows in
      try await rows.all(AppVersionRecord.self, where: [.equals("owner", owner), .equals("app", app)])
        .first { $0.sha256 == sha256 }?.file
    }
    guard let file else { throw AppPackageCacheError.notStored("\(app)/\(sha256)") }
    let key: FileKey
    do { key = try FileKey(file) } catch { throw AppPackageCacheError.notStored("\(file): \(error)") }
    return try await cache.package(sha256: sha256, key: key)
  }
}
