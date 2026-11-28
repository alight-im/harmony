import Foundation
import HarmonyCore
import KwiftDB

/// One person's memory read at one moment: what the prompt shows, how many
/// `memory_history` entries it includes, and the entries from a given one on
/// (docs/DATA.md, Memory in prompts). It is the main memory, or Work's: the
/// work profile and the work pages (docs/DATA.md, Work memory).
///
/// Everything is read in one transaction, so the count and the memory always
/// agree: an entry is written in the same mutation as the change it records.
struct MemorySnapshot: Sendable {
  /// The profile and the page index.
  var memory: AgentMemory
  /// How many entries the trail has: the memory includes them all.
  var entries: Int64
  /// The entries from the asked-for one on, of this memory only, oldest
  /// first.
  var history: [MemoryHistoryRecord]
  /// This memory's pages, for the index lines of the entries.
  var pages: [MemoryPageRecord]

  /// Reads `owner`'s main memory, or Work's when `work` is set, with its
  /// entries from `start` on; none when `start` is nil.
  static func read(
    owner: String, database: Database, historyFrom start: Int64?, work: Bool = false
  ) async throws -> MemorySnapshot {
    try await WorkerReads.read(database) { rows in
      let document = try await rows.find(MemoryDocumentRecord.Key(owner: owner))
      let pages = try await rows.all(MemoryPageRecord.self, where: [.equals("owner", owner)])
        .filter { $0.isWork == work }
      let last = try await rows.all(
        MemoryHistoryRecord.self, where: [.equals("owner", owner)],
        orderedBy: [Order(column: "entry", direction: .descending)], limit: 1
      ).first
      var history: [MemoryHistoryRecord] = []
      if let start {
        history = try await rows.all(
          MemoryHistoryRecord.self,
          where: [
            .equals("owner", owner),
            .compare(Comparison(column: "entry", relation: .greaterOrEqual, value: .number(Number(start)))),
          ],
          orderedBy: [Order(column: "entry", direction: .ascending)]
        ).filter { $0.isWork == work }
      }
      let text = work ? document?.work : document?.document
      let profile = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let index = pages.map { AgentMemory.indexLine(id: $0.page, title: $0.title, summary: $0.summary) }
      return MemorySnapshot(
        memory: AgentMemory(profile: profile, pages: index.joined(separator: "\n"), work: work),
        entries: (last?.entry ?? -1) + 1, history: history, pages: pages)
    }
  }

  /// The entries read as changes a conversation can be told, leaving out
  /// the ones `conversation` caused: its model saw them happen. A page
  /// entry names the page's index line as it is now, or nil when the page
  /// is gone; an entry from before page ids were kept is matched by title,
  /// and left out when no page has it.
  func changes(excluding conversation: String) -> [AgentMemoryChange] {
    history.compactMap { entry in
      guard entry.conversation != conversation else { return nil }
      guard entry.isPage else {
        return AgentMemoryChange(entry: entry.entry, subject: .profile(detail: entry.detail, changes: entry.changes))
      }
      guard let id = entry.page ?? pages.first(where: { $0.title == entry.title })?.page else { return nil }
      let line = pages.first { $0.page == id }.map {
        AgentMemory.indexLine(id: $0.page, title: $0.title, summary: $0.summary)
      }
      return AgentMemoryChange(entry: entry.entry, subject: .page(id: id, line: line))
    }
  }
}
