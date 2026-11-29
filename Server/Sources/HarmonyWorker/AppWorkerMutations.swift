import HarmonyCore

/// The server's mutations for Apps (PLUGIN_ARCHITECTURE.md, Every device has
/// every App; The Plugins page).
enum AppWorkerMutations {
  /// How many versions of an App an account keeps.
  static let keptVersions = 5

  /// Makes `app_catalog` the published Apps, and gives every account (every
  /// `accounts` row and the server's owner) each built-in App at its
  /// published version: enabled the first time, its current version moved
  /// forward after, the oldest versions past ``keptVersions`` dropped. A
  /// built-in App no longer published leaves every account that has it as
  /// built in (``AppRemoval``): an App the operator withdraws is gone
  /// everywhere, and never comes back from a stale publication.
  /// Answers how many rows it changed.
  static func publishCatalog(_ rows: HarmonyRows, _ publication: AppCatalogPublication) async throws -> Int {
    var changed = 0
    let published = Set(publication.apps.map(\.app))
    for old in try await rows.all(AppCatalogRecord.self) where !published.contains(old.app) {
      try await rows.remove(old.key)
      changed += 1
    }
    for app in publication.apps {
      let record = AppCatalogRecord(
        app: app.app, version: app.version, file: app.fileKey, size: app.size, sha256: app.sha256,
        details: app.details, sections: app.sections, updated: publication.at)
      if try await rows.find(record.key) != record {
        try await rows.save(record)
        changed += 1
      }
    }

    for record in try await rows.all(AppRecord.self) where record.builtIn && !published.contains(record.app) {
      try await AppRemoval.remove(record, in: rows)
      changed += 1
    }

    var owners = Set(try await rows.all(AccountRecord.self).map(\.owner))
    if let owner = publication.owner { owners.insert(owner) }
    for app in publication.apps where app.builtIn {
      for owner in owners {
        changed += try await giveBuiltIn(app, to: owner, rows: rows, at: publication.at)
      }
    }
    return changed
  }

  private static func giveBuiltIn(_ app: AppPublication, to owner: String, rows: HarmonyRows, at: Int64) async throws -> Int {
    let versionKey = AppVersionRecord.Key(owner: owner, app: app.app, version: app.version)
    // The same version uploaded again with other bytes is a patch: it
    // replaces that version's file and hash, so devices install it.
    if let held = try await rows.find(versionKey), held.sha256 == app.sha256 { return 0 }
    try await rows.save(AppVersionRecord(
      owner: owner, app: app.app, version: app.version, file: app.fileKey, size: app.size, sha256: app.sha256,
      details: app.details, uploaded: at))
    if var record = try await rows.find(AppRecord.Key(owner: owner, app: app.app)) {
      // Enabled or not stays the person's choice; the new version is current.
      record.current = app.version
      record.name = app.details.name
      record.builtIn = true
      record.updated = at
      try await rows.save(record)
    } else {
      try await rows.save(AppRecord(
        owner: owner, app: app.app, name: app.details.name, enabled: true, current: app.version, builtIn: true,
        updated: at))
    }
    let kept = try await rows.all(AppVersionRecord.self, where: [.equals("owner", owner), .equals("app", app.app)])
      .sorted { $0.uploaded > $1.uploaded }
    for old in kept.dropFirst(keptVersions) { try await rows.remove(old.key) }
    return 1
  }
}
