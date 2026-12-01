import Foundation
import HarmonyCore
import KwiftDB

/// The bodies of the memory librarian's and the prompt cache's server-only
/// mutations (docs/DATA.md, Memory). Each is safe to run twice.
enum MemoryWorkerMutations {
  /// Adds the fact unless one with the same text, ignoring case, is already
  /// kept. Answers whether it was added (true again on a repeated call).
  static func remember(_ rows: HarmonyRows, _ remember: MemoryRemember) async throws -> Bool {
    let record = remember.record
    if try await rows.find(record.key) != nil { return true }
    let text = record.text.lowercased()
    let kept = try await rows.all(MemoryRecord.self, where: [.equals("owner", record.owner)])
    guard !kept.contains(where: { $0.text.lowercased() == text }) else { return false }
    try await rows.save(record)
    return true
  }

  /// Writes the document while the row is still at `base`, adding 1 to its
  /// version and its `profile` entries to the trail. Answers whether it wrote.
  static func writeDocument(_ rows: HarmonyRows, _ write: MemoryDocumentWrite) async throws -> Bool {
    let existing = try await rows.find(MemoryDocumentRecord.Key(owner: write.owner))
    if write.work {
      guard (existing?.workVersion ?? 0) == write.base else { return false }
      var record = existing ?? MemoryDocumentRecord(owner: write.owner, document: "", version: 0)
      record.work = write.document
      record.workVersion = write.base + 1
      try await rows.save(record)
    } else {
      guard (existing?.version ?? 0) == write.base else { return false }
      try await rows.save(MemoryDocumentRecord(
        owner: write.owner, document: write.document, version: write.base + 1,
        voice: write.voice,
        manualEdited: existing?.manualEdited, updated: write.at, backfill: existing?.backfill,
        work: existing?.work, workVersion: existing?.workVersion
      ))
    }
    for note in write.history {
      try await MemoryMutations.appendHistory(
        MemoryHistoryRecord(
          owner: write.owner, entry: 0, at: write.at, kind: MemoryHistoryRecord.profileKind(work: write.work),
          detail: note.detail,
          changes: note.changes, reason: note.reason, conversation: note.conversation),
        in: rows)
    }
    return true
  }

  /// Creates or replaces the page and adds a `page` entry to the trail; a
  /// call that finds the page already as given does nothing.
  static func writePage(_ rows: HarmonyRows, _ write: MemoryPageWrite) async throws {
    var page = write.page
    let existing = try await rows.find(page.key)
    if let existing, existing.content == page.content, existing.title == page.title,
      existing.summary == page.summary
    { return }
    page.created = existing?.created ?? page.created
    try await rows.save(page)
    try await MemoryMutations.appendHistory(
      MemoryHistoryRecord(
        owner: page.owner, entry: 0, at: page.updated, kind: MemoryHistoryRecord.pageKind(work: page.isWork),
        title: page.title, detail: write.detail,
        changes: write.changes, reason: write.reason, page: page.page, conversation: write.conversation),
      in: rows)
  }

  /// Saves the prompt cache's row as given.
  static func pin(_ rows: HarmonyRows, _ record: PromptCacheRecord) async throws {
    try await rows.save(record)
  }
}
