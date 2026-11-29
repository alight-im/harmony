import Foundation
import KwiftDB

/// Migration 11: Apps name their publisher by id, and the name people read
/// is the publisher's own (docs/DATA.md, Publishers). Adds the `harmony`
/// publisher, named "Harmony", and has every App published as "Sunday"
/// (the name Harmony's Apps were packaged with) name it instead, in place
/// in `app_catalog` and `app_versions`.
struct HarmonyPublisherMigration: DatabaseMigration {
  let id = 11
  let name = "harmony-publisher"

  /// What Harmony's Apps named as their developer before publishers.
  static let formerName = "Sunday"

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let catalog = await database.tables()
    let publishers: Table
    if let existing = try await catalog.table(named: HarmonyTable.publishers.name) {
      publishers = existing
    } else {
      publishers = try await catalog.create(try HarmonyColumns.publishers)
    }
    if try await catalog.query(Query(table: publishers)).first(where: { $0["publisher"] == .text(PublisherRecord.harmony) }) == nil {
      let harmony = PublisherRecord(
        publisher: PublisherRecord.harmony, name: "Harmony", updated: Int64(Date().timeIntervalSince1970 * 1000))
      try await catalog.replace(Document(encoding: harmony), in: publishers)
    }
    let moved = try await moveApps(AppCatalogRecord.self, catalog) + moveApps(AppVersionRecord.self, catalog)
    log("\(name): the harmony publisher, \(moved) App rows moved from \(Self.formerName)")
    return "added the harmony publisher; \(moved) App rows name it"
  }

  func verify(_ database: Database) async throws {
    let catalog = await database.tables()
    guard let publishers = try await catalog.table(named: HarmonyTable.publishers.name),
      try await catalog.query(Query(table: publishers)).contains(where: { $0["publisher"] == .text(PublisherRecord.harmony) })
    else { throw KwiftDBError.invalidRow("\(name): no harmony publisher") }
    for type in [AppCatalogRecord.self as any PublishedAppRow.Type, AppVersionRecord.self] {
      guard let table = try await catalog.table(named: type.table.name) else { continue }
      for row in try await catalog.query(Query(table: table)) {
        guard try type.publisher(of: row) != Self.formerName else {
          throw KwiftDBError.invalidRow("\(name): a \(type.table.name) row still names \(Self.formerName)")
        }
      }
    }
  }

  /// Has each row of `Record` naming the former publisher name the harmony
  /// publisher; answers how many it changed.
  private func moveApps<Record: PublishedAppRow>(_ type: Record.Type, _ catalog: TableCatalog) async throws -> Int {
    guard let table = try await catalog.table(named: Record.table.name) else { return 0 }
    var moved = 0
    for row in try await catalog.query(Query(table: table)) {
      var record = try ValueDecoder().decode(Record.self, from: .document(row))
      guard record.details.publisher == Self.formerName else { continue }
      record.details.publisher = PublisherRecord.harmony
      try await catalog.replace(Document(encoding: record), in: table)
      moved += 1
    }
    return moved
  }
}

/// A stored row carrying an App's details.
protocol PublishedAppRow: HarmonyRecord, Codable {
  var app: String { get }
  var version: String { get }
  var details: AppDetails { get set }
}

extension PublishedAppRow {
  static func publisher(of row: Document) throws -> String {
    try ValueDecoder().decode(Self.self, from: .document(row)).details.publisher
  }
}

extension AppCatalogRecord: PublishedAppRow {}
extension AppVersionRecord: PublishedAppRow {}
