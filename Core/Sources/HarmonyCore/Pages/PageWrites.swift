import AlightPaperKit
import KwiftDB

/// The one place pages are written, for `harmony-page-save`,
/// `harmony-page-delete` and the worker's server-only twins (docs/PAGES.md,
/// Operations), so the page rules, `version`, `changedBy` and the
/// `page.updated` hook runs hold whoever writes.
public enum PageWrites {
  /// Creates or replaces `save.page` for `owner` and answers the stored row.
  ///
  /// - Throws: `FunctionFailure.refused` for a page that breaks a rule, a
  ///   stale `expectedVersion`, or a project that does not exist.
  public static func save(_ save: PageSave, owner: String, rows: HarmonyRows) async throws -> PageRecord {
    try Check.id(save.page, "page")
    do {
      try PageRules.check(title: save.title, blocks: save.blocks)
    } catch {
      throw FunctionFailure.refused(error.description)
    }
    let existing = try await rows.find(PageRecord.Key(owner: owner, page: save.page))
    if let expected = save.expectedVersion, let existing, existing.version != expected {
      throw FunctionFailure.refused(
        "The page changed since you read it (version \(expected), now \(existing.version)). Read it again.")
    }
    let record = PageRecord(
      owner: owner, page: save.page, parent: save.parent, title: save.title,
      icon: save.icon, section: save.section, blocks: save.blocks, order: save.order,
      project: try await rows.project(save.project, owner: owner),
      version: (existing?.version ?? 0) + 1,
      changedBy: save.app,
      legacyBlocks: existing?.blocks == save.blocks ? existing?.legacyBlocks : nil,
      created: existing?.created ?? save.at, updated: save.at
    )
    try await rows.save(record)
    try await PageHookRuns.add(
      owner: owner, page: record.page, version: record.version, change: existing == nil ? .created : .updated,
      by: save.app, at: save.at, rows: rows)
    return record
  }

  /// Deletes `target.page` of `owner`; answers the deleted row, or nil when
  /// there was none.
  @discardableResult
  public static func delete(_ target: PageTarget, owner: String, rows: HarmonyRows) async throws -> PageRecord? {
    let key = PageRecord.Key(owner: owner, page: target.page)
    guard let existing = try await rows.find(key) else { return nil }
    try await rows.remove(key)
    try await PageHookRuns.add(
      owner: owner, page: existing.page, version: existing.version, change: .deleted, by: target.app,
      at: target.at ?? existing.updated, rows: rows)
    return existing
  }
}
