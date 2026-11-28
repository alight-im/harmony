import Foundation

/// The memory changes a reply can tell its conversation: those made after the
/// memory its cached instructions hold (docs/DATA.md, Memory in prompts).
///
/// The instructions' memory includes every `memory_history` entry below
/// `base`. `changes` are the entries from `base` up to `end` that the
/// conversation did not cause itself. A turn gives only the ones its
/// transcript has not been told (``AgentMemorySeen``), so each change
/// reaches each conversation once and the cached prefix never changes.
public struct AgentMemoryChanges: Sendable, Equatable {
  /// How many entries the instructions' memory includes.
  public var base: Int64
  /// How many entries exist now: the memory the reply reads includes them all.
  public var end: Int64
  /// The entries from `base` to `end` other conversations or people caused,
  /// oldest first: of Work memory in a Work conversation, else of the main
  /// memory (docs/DATA.md, Work memory).
  public var changes: [AgentMemoryChange]
  /// Whether these are Work memory's changes.
  public var work: Bool

  public init(base: Int64, end: Int64, changes: [AgentMemoryChange], work: Bool = false) {
    self.base = base
    self.end = end
    self.changes = changes
    self.work = work
  }

  /// The changes a transcript that has been told `seen` still needs.
  public func pending(after seen: AgentMemorySeen?) -> [AgentMemoryChange] {
    changes.filter { change in !(seen?.covers(change.entry) ?? false) }
  }

  /// What the transcript has been told once the pending changes are added
  /// to it: their range joined with `seen` when the two meet, else theirs
  /// alone, because a range wholly below `base` adds nothing the
  /// instructions do not hold.
  public func seen(after seen: AgentMemorySeen?) -> AgentMemorySeen {
    guard let seen, seen.to >= base else { return AgentMemorySeen(from: base, to: end) }
    return AgentMemorySeen(from: min(seen.from, base), to: max(seen.to, end))
  }

  /// The `agent.memory-update` note telling `pending`: the profile's changes
  /// in order, then the pages added or changed and the pages deleted, each
  /// page once with its index line as it is now.
  func note(_ pending: [AgentMemoryChange], prompts: AgentPromptLibrary) throws -> String {
    var parts: [String] = []
    var pageOrder: [String] = []
    var pageLines: [String: String?] = [:]
    for change in pending {
      switch change.subject {
      case .profile(let detail, let changes):
        // A change already spelled out in the detail is not repeated.
        let listed = changes.flatMap { detail.contains($0) ? nil : $0 } ?? ""
        parts.append(try prompts.render(
          section: AgentPromptLibrary.memoryUpdateProfileSection, values: ["detail": detail, "changes": listed]
        ).trimmingCharacters(in: .whitespacesAndNewlines))
      case .page(let id, let line):
        if pageLines[id] == nil { pageOrder.append(id) }
        pageLines[id] = .some(line)
      }
    }
    let changed = pageOrder.compactMap { pageLines[$0] ?? nil }
    let deleted = pageOrder.filter { (pageLines[$0] ?? nil) == nil }
    if !changed.isEmpty {
      parts.append(try prompts.render(
        section: AgentPromptLibrary.memoryUpdatePagesSection, values: ["pages": changed.joined(separator: "\n")]))
    }
    if !deleted.isEmpty {
      parts.append(try prompts.render(
        section: AgentPromptLibrary.memoryUpdateDeletedPagesSection,
        values: ["pages": deleted.map { "[[\($0)]]" }.joined(separator: ", ")]))
    }
    return try prompts.render(
      section: AgentPromptLibrary.memoryUpdateSection, values: ["changes": parts.joined(separator: "\n\n")])
  }
}
