import HarmonyCore
import KwiftDB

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
  static func publishCatalog(_ rows: HarmonyRows, _ given: AppCatalogPublication) async throws -> AppCatalogAnswer {
    var changed = 0
    // Every package a row stopped naming; answered if no row names it at the end.
    var superseded: [UnreferencedAppPackage] = []
    // An App is published only as a publisher its publishing account is a
    // member of; the package's own word is never taken (docs/DATA.md,
    // Publishers). A refused one is left exactly as it was: neither
    // published again nor taken from anyone.
    let (publication, refused) = try await checkPublishers(given, rows)
    let published = Set(publication.apps.map(\.app)).union(refused)
    for old in try await rows.all(AppCatalogRecord.self) where !published.contains(old.app) {
      try await rows.remove(old.key)
      superseded.append(UnreferencedAppPackage(app: old.app, sha256: old.sha256, file: old.file))
      changed += 1
    }
    for app in publication.apps {
      var record = AppCatalogRecord(
        app: app.app, version: app.version, file: app.fileKey, size: app.size, sha256: app.sha256,
        details: app.details, sections: app.sections, updated: publication.at)
      let stored = try await rows.find(record.key)
      // The publication time changes on every boot. It is the time of a
      // content change, never part of the decision to rewrite the catalog.
      record.updated = stored?.updated ?? publication.at
      if stored != record {
        record.updated = publication.at
        try await rows.save(record)
        if let stored, stored.sha256 != record.sha256 {
          superseded.append(UnreferencedAppPackage(app: stored.app, sha256: stored.sha256, file: stored.file))
        }
        changed += 1
      }
      // A new version's functions, or a version published before they were kept.
      if let functions = app.functions, !functions.isEmpty {
        let changedPackage = stored?.version != app.version || stored?.sha256 != app.sha256
        if !changedPackage {
          let kept = try await rows.all(AppFunctionRecord.self, where: [
            .equals("app", app.app), .equals("version", app.version),
          ], limit: 1)
          if !kept.isEmpty { continue }
        }
        changed += try await storeFunctions(functions, of: app, rows: rows)
      }
    }

    // An App given to an account only because it was built in leaves it once
    // it is no longer published built in, whether unpublished or made an
    // ordinary App: a device holds only the Apps its account installed
    // (PLUGIN_ARCHITECTURE.md, Every device holds only its installed Apps).
    // A refused App is left as it was, so it counts as still built in.
    let publishedBuiltIn = Set(publication.apps.filter(\.builtIn).map(\.app)).union(refused)
    for record in try await rows.all(AppRecord.self) where record.builtIn && !publishedBuiltIn.contains(record.app) {
      superseded += try await rows.all(AppVersionRecord.self, where: [
        .equals("owner", record.owner), .equals("app", record.app),
      ]).map { UnreferencedAppPackage(app: $0.app, sha256: $0.sha256, file: $0.file) }
      try await AppRemoval.remove(record, in: rows)
      changed += 1
    }

    var owners = Set(try await rows.all(AccountRecord.self).map(\.owner))
    if let owner = publication.owner { owners.insert(owner) }
    for app in publication.apps where app.builtIn {
      for owner in owners {
        changed += try await giveBuiltIn(app, to: owner, rows: rows, at: publication.at, superseded: &superseded)
      }
    }
    return AppCatalogAnswer(
      changed: changed, refused: refused.sorted(), unreferenced: try await unreferenced(superseded, rows))
  }

  /// The packages of `candidates` that no `app_versions` row (found by its
  /// `by-sha256` index) and no `app_catalog` row names, once each.
  static func unreferenced(_ candidates: [UnreferencedAppPackage], _ rows: HarmonyRows) async throws -> [UnreferencedAppPackage] {
    var seen: Set<String> = []
    var answer: [UnreferencedAppPackage] = []
    for candidate in candidates where seen.insert(candidate.sha256).inserted {
      let versions = try await rows.all(AppVersionRecord.self, where: [.equals("sha256", candidate.sha256)], limit: 1)
      guard versions.isEmpty else { continue }
      guard try await rows.find(AppCatalogRecord.Key(app: candidate.app))?.sha256 != candidate.sha256 else { continue }
      answer.append(candidate)
    }
    return answer
  }

  /// Replaces the `app_functions` rows of `app`'s version with `functions`,
  /// in their order (docs/DATA.md, App functions); answers how many rows
  /// it wrote.
  static func storeFunctions(_ functions: [AppDetails.Function], of app: AppPublication, rows: HarmonyRows) async throws -> Int {
    let named: [Condition] = [.equals("app", app.app), .equals("version", app.version)]
    for old in try await rows.all(AppFunctionRecord.self, where: named) { try await rows.remove(old.key) }
    for (order, function) in functions.enumerated() {
      try await rows.save(AppFunctionRecord(app: app.app, version: app.version, function: function, order: order))
    }
    return functions.count
  }

  /// `publication` with each App's details naming the publisher it is
  /// published as, and the Apps refused because their publishing account is
  /// not a member of that publisher. A description from before publishers
  /// were checked names no account: it is the server owner's, the operator
  /// who wrote it.
  static func checkPublishers(
    _ publication: AppCatalogPublication, _ rows: HarmonyRows
  ) async throws -> (AppCatalogPublication, refused: Set<String>) {
    var checked = publication
    checked.apps = []
    var refused: Set<String> = []
    let publishers = try await rows.all(PublisherRecord.self)
    for var app in publication.apps {
      // Devices get only the ungrouped functions and the groups' counts,
      // whatever the description holds; every function goes to app_functions
      // (docs/DATA.md, App functions).
      let all = app.functions ?? app.details.functions
      app.details = app.details.listing(of: all)
      app.functions = all
      let account = app.publishedBy ?? publication.owner
      let record: PublisherRecord?
      if let named = app.publisher ?? (app.publishedBy == nil ? app.details.publisher : nil) {
        record = publishers.first { $0.publisher == named }
      } else {
        // None named: the publishing account's own publisher, when it has one.
        let own = publishers.filter { account.map($0.members.contains) ?? false }
        record = own.count == 1 ? own[0] : nil
      }
      guard let record, let account, record.members.contains(account) else {
        refused.insert(app.app)
        continue
      }
      app.details.publisher = record.publisher
      checked.apps.append(app)
    }
    return (checked, refused)
  }

  private static func giveBuiltIn(
    _ app: AppPublication, to owner: String, rows: HarmonyRows, at: Int64, superseded: inout [UnreferencedAppPackage]
  ) async throws -> Int {
    let versionKey = AppVersionRecord.Key(owner: owner, app: app.app, version: app.version)
    // The same version uploaded again with other bytes is a patch: it
    // replaces that version's file and hash, so devices install it.
    let held = try await rows.find(versionKey)
    if let held, held.sha256 == app.sha256 { return 0 }
    if let held { superseded.append(UnreferencedAppPackage(app: held.app, sha256: held.sha256, file: held.file)) }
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
    for old in kept.dropFirst(keptVersions) {
      try await rows.remove(old.key)
      superseded.append(UnreferencedAppPackage(app: old.app, sha256: old.sha256, file: old.file))
    }
    return 1
  }
}
