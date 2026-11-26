import HarmonyCore

/// Turns V1 memory (facts, pages, the profile document, history and backfill state) into V2 rows.
enum MemoryMapper {
  /// An empty `durability` becomes nil; every other field is carried as is.
  static func facts(owner: String, memories: [LegacyMemory]) -> [MemoryRecord] {
    memories.map {
      MemoryRecord(
        owner: owner, memory: $0.id, text: $0.text, reason: $0.reason, source: $0.source,
        durability: $0.durability.isEmpty ? nil : $0.durability, created: $0.created)
    }
  }

  static func pages(owner: String, pages: [LegacyMemoryPage]) -> [MemoryPageRecord] {
    pages.map {
      MemoryPageRecord(owner: owner, page: $0.id, title: $0.title, summary: $0.summary, content: $0.content, created: $0.created, updated: $0.updated)
    }
  }

  /// The profile from `memory.document` with the backfill state from `memory.backfill`; nil when
  /// neither setting exists. A time of 0 (never) becomes nil.
  static func document(owner: String, settings: LegacySettings, consumed: inout Set<String>) -> MemoryDocumentRecord? {
    let document = settings["memory.document"]
    let backfill = settings["memory.backfill"]
    guard document != nil || backfill != nil else { return nil }
    consumed.insert("memory.document")
    consumed.insert("memory.backfill")
    let manual = document?.int("manual_edited_at") ?? 0
    let updated = document?.int("updated_at") ?? 0
    let error = backfill?.text("error") ?? ""
    return MemoryDocumentRecord(
      owner: owner,
      document: document?.text("document") ?? "",
      version: document?.int("version") ?? 0,
      manualEdited: manual == 0 ? nil : manual,
      updated: updated == 0 ? nil : updated,
      backfill: backfill.map {
        MemoryBackfill(
          status: $0.text("status"), processed: $0.int("processed"), added: $0.int("added"),
          error: error.isEmpty ? nil : error, updated: $0.int("updated"))
      }
    )
  }

  /// One row per entry of `memory.history`, numbered from 0 in the order V1 kept them (oldest first).
  static func history(owner: String, settings: LegacySettings, consumed: inout Set<String>) -> [MemoryHistoryRecord] {
    guard let list = settings["memory.history"] else { return [] }
    consumed.insert("memory.history")
    return list.items.enumerated().map { position, item in
      let title = item.text("title")
      return MemoryHistoryRecord(
        owner: owner, entry: Int64(position), at: item.int("at"), kind: item.text("kind"),
        title: title.isEmpty ? nil : title, detail: item.text("detail"))
    }
  }
}
