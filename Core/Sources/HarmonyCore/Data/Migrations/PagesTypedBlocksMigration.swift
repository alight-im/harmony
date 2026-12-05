import AlightPaperKit
import KwiftDB

/// Migration 3: pages keep typed blocks instead of JSON text (docs/PAGES.md,
/// Migration 3).
///
/// Every row is converted before anything changes; a row that cannot be
/// converted fails the migration with every such page listed. Then `pages` is
/// remade with the current schema and every row is carried across with its
/// typed `blocks`, `version` 1, and the V1 editor JSON in `legacyBlocks`
/// where there was some. A database without `pages`, or whose table already
/// has the current schema, is left as it is.
struct PagesTypedBlocksMigration: DatabaseMigration {
  let id = 3
  let name = "pages-typed-blocks"

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let catalog = await database.tables()
    guard let existing = try await catalog.table(named: HarmonyTable.pages.name) else { return "no pages table" }
    let current = try HarmonyColumns.pages
    guard existing.schema != current else { return "pages already has typed blocks" }

    let rows = try await catalog.query(Query(table: existing))
    var converted: [Document] = []
    var failures: [String] = []
    var legacyCount = 0
    for row in rows {
      let owner = Self.text(row, "owner") ?? "?"
      let page = Self.text(row, "page") ?? "?"
      do {
        let blocksText = Self.text(row, "blocks") ?? ""
        let conversion = try LegacyPageBlocks.convert(blocksText)
        let title = Self.text(row, "title") ?? ""
        do {
          try PageRules.check(title: title, blocks: conversion.blocks)
        } catch {
          throw LegacyPageBlocks.Failure.brokenRule(error)
        }
        var fields = row.fields.filter { !["blocks", "version", "changedBy", "legacyBlocks"].contains($0.name) }
        fields.append(DocumentField("blocks", try ValueEncoder().encode(conversion.blocks)))
        fields.append(DocumentField("version", .number(Number(Int64(1)))))
        if let legacy = conversion.legacy {
          fields.append(DocumentField("legacyBlocks", .text(legacy)))
          legacyCount += 1
        }
        converted.append(try Document(fields))
      } catch {
        failures.append("(\(owner), \(page)): \(error)")
      }
    }
    guard failures.isEmpty else {
      throw KwiftDBError.invalidRow("pages-typed-blocks cannot convert \(failures.count) pages: " + failures.joined(separator: "; "))
    }
    try await catalog.drop(existing)
    let replacement = try await catalog.create(current)
    for document in converted { try await catalog.insert(document, into: replacement) }
    log("pages-typed-blocks: carried \(converted.count) pages across, \(legacyCount) from V1's editor format")
    return "typed the blocks of \(converted.count) pages (\(legacyCount) kept their V1 JSON in legacyBlocks)"
  }

  /// The text field `name` of `row`, or nil when it has none.
  private static func text(_ row: Document, _ name: String) -> String? {
    guard case .text(let text)? = row[name] else { return nil }
    return text
  }

  /// The table has the current schema and every row reads as a page that
  /// keeps the page rules.
  func verify(_ database: Database) async throws {
    let catalog = await database.tables()
    guard let table = try await catalog.table(named: HarmonyTable.pages.name) else { return }
    guard table.schema == (try HarmonyColumns.pages) else {
      throw KwiftDBError.invalidSchema("pages does not have the current schema after typing its blocks")
    }
    for row in try await catalog.query(Query(table: table)) {
      let page = try row.decode(PageRecord.self)
      do {
        try PageRules.check(title: page.title, blocks: page.blocks)
      } catch {
        throw KwiftDBError.invalidRow("page (\(page.owner), \(page.page)) breaks a page rule: \(error.description)")
      }
    }
  }
}
