import Foundation
import HarmonyCore
import KwiftDB

/// One person's memory as a reply sees it: the profile and page index for the
/// prompt, and the tools that read and change it (docs/DATA.md, Memory).
///
/// A Work conversation's is Work memory: the work profile and the work pages
/// in the prompt, what it saves going to Work memory, and the main profile
/// and pages readable on demand. An ordinary conversation never sees Work
/// memory (docs/DATA.md, Work memory).
///
/// Reads go to this instance's own copy of the database. Changes go through
/// the leader's server-only mutations, or to the librarian, which folds them
/// into the profile in the background.
struct MemoryTools: Sendable {
  let owner: String
  let database: Database
  /// Where page writes go; nil gives only the reading tools.
  var server: SyncServer?
  /// Who folds facts and corrections into the profile.
  var librarian: MemoryLibrarian?
  /// The conversation the reply runs in: what it saves is recorded as
  /// coming from it, and it is never told those changes again (docs/DATA.md,
  /// Memory in prompts).
  var conversation: String = "tool"
  /// Whether the conversation is a Work conversation.
  var work = false
  var now: @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }

  /// The profile document and the page index; both empty when the person
  /// has neither.
  func memory() async throws -> AgentMemory {
    let owner = owner
    let document: MemoryDocumentRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(MemoryDocumentRecord.Key(owner: owner))
    }
    let text = work ? document?.work : document?.document
    let profile = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return AgentMemory(profile: profile, pages: try await pageIndex(), work: work)
  }

  /// The index of the pages of this memory (Work's or the main one), one
  /// line each.
  func pageIndex() async throws -> String {
    let owner = owner
    let work = work
    let pages: [MemoryPageRecord] = try await WorkerReads.read(database) { rows in
      try await rows.all(MemoryPageRecord.self, where: [.equals("owner", owner)])
    }.filter { $0.isWork == work }
    return pages.map { AgentMemory.indexLine(id: $0.page, title: $0.title, summary: $0.summary) }.joined(separator: "\n")
  }

  /// The tools a reply gets: reading always, and saving when there is a
  /// server and a librarian.
  var tools: [any AnyAgentTool] {
    var tools: [any AnyAgentTool] = [
      AgentTool<ReadMemoryPageInput, String>(name: "read_memory_page") { input in
        try await readPage(input.id)
      },
      AgentTool<SearchMemoriesInput, String>(name: "search_memories") { input in
        try await search(input.query, limit: min(max(input.limit ?? 8, 1), 25))
      },
    ]
    if work {
      tools.append(AgentTool<ReadMainProfileInput, String>(name: "read_main_profile") { _ in
        try await mainProfile()
      })
    }
    guard let server, let librarian else { return tools }
    tools += [
      AgentTool<RememberInput, String>(name: "remember") { input in
        try await remember(input, server: server, librarian: librarian)
      },
      AgentTool<ReviseMemoryInput, String>(name: "revise_memory") { input in
        let corrections = input.corrections.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty }
        guard !corrections.isEmpty else { return "Nothing to revise." }
        for correction in corrections {
          librarian.enqueue(.revise(owner: owner, instruction: correction, conversation: conversation, work: work))
        }
        return "Queued \(corrections.count) separate correction\(corrections.count == 1 ? "" : "s"); each will have its own history entry."
      },
      AgentTool<SaveMemoryPageInput, String>(name: "save_memory_page") { input in
        try await savePage(input, server: server, librarian: librarian)
      },
    ]
    return tools
  }

  /// The person's main profile, which a Work conversation reads only when
  /// it needs it.
  func mainProfile() async throws -> String {
    let owner = owner
    let document: MemoryDocumentRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(MemoryDocumentRecord.Key(owner: owner))
    }
    let profile = document?.document.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return profile.isEmpty ? "The profile is empty." : profile
  }

  /// The page in full, or the index when there is no such page. Work reads
  /// every page; an ordinary conversation never a work page.
  func readPage(_ id: String) async throws -> String {
    let key = MemoryPageRecord.Key(owner: owner, page: MemoryText.slug(id))
    let found: MemoryPageRecord? = try await WorkerReads.read(database) { rows in try await rows.find(key) }
    if let page = found, work || !page.isWork { return "# \(page.title)\n\n\(page.content)" }
    let index = try await pageIndex()
    return "No such page. Pages:\n" + (index.isEmpty ? "(none)" : index)
  }

  /// Saved facts and pages that share words with `query`, best first; an
  /// ordinary conversation's search leaves work pages out.
  ///
  /// A page's title and summary count twice as much as its content.
  func search(_ query: String, limit: Int) async throws -> String {
    let owner = owner
    let memories: [MemoryRecord] = try await WorkerReads.read(database) { rows in
      try await rows.all(MemoryRecord.self, where: [.equals("owner", owner)])
    }
    let work = work
    let pages: [MemoryPageRecord] = try await WorkerReads.read(database) { rows in
      try await rows.all(MemoryPageRecord.self, where: [.equals("owner", owner)])
    }.filter { work || !$0.isWork }
    let terms = MemoryText.words(query)
    var hits: [(score: Int, line: String)] = []
    for memory in memories {
      let score = MemoryText.score(terms, memory.text)
      if score > 0 { hits.append((score, "- \(memory.text)")) }
    }
    for page in pages {
      let score = MemoryText.score(terms, page.title + " " + page.summary) * 2 + MemoryText.score(terms, page.content)
      if score > 0 {
        hits.append((score, "- Page [[\(page.page)]] \(page.title): \(page.summary) (read_memory_page for the full text)"))
      }
    }
    // A stable sort, so ties keep facts before pages and storage order.
    let ranked = hits.enumerated()
      .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
      .prefix(limit)
      .map(\.element.line)
    return ranked.isEmpty ? "Nothing in memory matches that." : ranked.joined(separator: "\n")
  }

  private func remember(_ input: RememberInput, server: SyncServer, librarian: MemoryLibrarian) async throws -> String {
    let content = input.content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard content.count >= 8 else { return "Not saved: the fact is empty or too short." }
    guard !MemoryText.looksSecret(content) else { return "Not saved: it looks like a secret or credential." }
    let record = MemoryRecord(
      owner: owner, memory: UUID().uuidString.lowercased(), text: content, reason: input.reason ?? "",
      source: conversation, durability: input.durability, created: now())
    guard try await server.call(.memoryRemember, MemoryRemember(record: record), answer: Bool.self) else {
      return "Already remembered."
    }
    librarian.enqueue(.remember(owner: owner, fact: content, reason: input.reason, conversation: conversation, work: work))
    return "Saved."
  }

  private func savePage(_ input: SaveMemoryPageInput, server: SyncServer, librarian: MemoryLibrarian) async throws -> String {
    let id = MemoryText.slug(input.id.flatMap { $0.isEmpty ? nil : $0 } ?? input.title)
    guard !id.isEmpty, !input.content.isEmpty else { return "Not saved: a page needs a title and content." }
    guard !MemoryText.looksSecret(input.content) else { return "Not saved: it looks like it holds a secret or credential." }
    let key = MemoryPageRecord.Key(owner: owner, page: id)
    let existing: MemoryPageRecord? = try await WorkerReads.read(database) { rows in try await rows.find(key) }
    // Each memory writes only its own pages: Work reads the main pages but
    // never rewrites them, and an ordinary conversation never sees Work's.
    if let existing, existing.isWork != work {
      return "Not saved: the id [[\(id)]] is taken; choose another."
    }
    let at = now()
    let page = MemoryPageRecord(
      owner: owner, page: id, title: input.title, summary: input.summary, content: input.content,
      created: existing?.created ?? at, updated: at, work: work ? true : nil)
    try await server.call(.memoryPageWrite, MemoryPageWrite(
      page: page, detail: existing == nil ? "Created the page during a conversation." : "Rewrote the page during a conversation.",
      changes: input.content, reason: "Saved by Harmony during a conversation.", conversation: conversation))
    if existing == nil {
      librarian.enqueue(.remember(
        owner: owner, fact: "Memory page [[\(id)]] \"\(input.title)\" holds the details on: \(input.summary)",
        reason: "A new memory page was saved during a conversation.", conversation: conversation, work: work))
    }
    return "\(existing == nil ? "Saved" : "Updated") page [[\(id)]]."
  }
}
