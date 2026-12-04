import Foundation
import KwiftDB

/// `harmony-memory-document-save`, `harmony-conversation-instructions-save`,
/// `harmony-memory-delete`, `harmony-memory-page-save` and `-page-delete`.
///
/// A person's edit of the profile or of a page, and a page's deletion, also
/// adds an entry to the `memory_history` trail (docs/DATA.md), numbered after
/// the last one. A profile edit's entry lists the lines it removed and added,
/// so a conversation can be told the edit without the whole document.
public enum MemoryMutations {
  /// The `memory_history.detail` of an edit a person made.
  static let editedByHand = "Edited by hand"
  /// The `memory_history.detail` of a page a person deleted.
  static let deletedByHand = "Deleted by hand"

  static let saveDocument = MutationFunction(name: HarmonyMutationName.memoryDocumentSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(MemoryDocumentSave.self, from: arguments)
    guard save.document.count <= Check.maximumText else { throw FunctionFailure.refused("the document is too long") }
    let rows = HarmonyRows(run)
    let existing = try await rows.find(MemoryDocumentRecord.Key(owner: owner))
    let record = MemoryDocumentRecord(
      owner: owner, document: save.document, version: (existing?.version ?? 0) + 1,
      voice: existing?.voice,
      manualEdited: save.at, updated: save.at, backfill: existing?.backfill,
      work: existing?.work, workVersion: existing?.workVersion,
      conversationInstructions: existing?.conversationInstructions
    )
    try await rows.save(record)
    try await appendHistory(
      MemoryHistoryRecord(
        owner: owner, entry: 0, at: save.at, kind: "profile", detail: editedByHand,
        changes: MemoryLineChanges.between(existing?.document ?? "", save.document)),
      in: rows)
    return try Check.answer(record)
  }

  static let saveInstructions = MutationFunction(
    name: HarmonyMutationName.conversationInstructionsSave.rawValue
  ) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(ConversationInstructionsSave.self, from: arguments)
    guard save.instructions.count <= ConversationInstructions.limit else {
      throw FunctionFailure.refused("the instructions are too long: at most \(ConversationInstructions.limit) characters")
    }
    let rows = HarmonyRows(run)
    var record = try await rows.find(MemoryDocumentRecord.Key(owner: owner))
      ?? MemoryDocumentRecord(owner: owner, document: "", version: 0)
    guard try await setInstructions(
      save.instructions, on: &record,
      noting: MemoryHistoryRecord(
        owner: owner, entry: 0, at: save.at, kind: MemoryHistoryRecord.instructionsKind, detail: editedByHand),
      in: rows)
    else { return try Check.answer(record) }
    // A librarian at work on the version it read starts over on this one.
    record.version += 1
    record.updated = save.at
    try await rows.save(record)
    return try Check.answer(record)
  }

  /// Puts `text` on `record` as its conversation instructions and adds
  /// `note`, with the lines that changed, to the trail. Answers false, having
  /// done nothing, when they already say that.
  public static func setInstructions(
    _ text: String, on record: inout MemoryDocumentRecord, noting note: MemoryHistoryRecord, in rows: HarmonyRows
  ) async throws -> Bool {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let before = record.conversationInstructions ?? ""
    guard text != before else { return false }
    record.conversationInstructions = text.isEmpty ? nil : text
    var note = note
    note.changes = MemoryLineChanges.between(before, text)
    try await appendHistory(note, in: rows)
    return true
  }

  static let delete = MutationFunction(name: HarmonyMutationName.memoryDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(MemoryTarget.self, from: arguments)
    try await HarmonyRows(run).remove(MemoryRecord.Key(owner: owner, memory: target.memory))
    return .bool(true)
  }

  static let savePage = MutationFunction(name: HarmonyMutationName.memoryPageSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(MemoryPageSave.self, from: arguments)
    guard save.content.count <= Check.maximumText else { throw FunctionFailure.refused("the page is too long") }
    let rows = HarmonyRows(run)
    guard var page = try await rows.find(MemoryPageRecord.Key(owner: owner, page: save.page)) else {
      throw FunctionFailure.refused("no such memory page")
    }
    page.content = save.content
    page.updated = save.at
    try await rows.save(page)
    try await appendHistory(
      MemoryHistoryRecord(
        owner: owner, entry: 0, at: save.at, kind: MemoryHistoryRecord.pageKind(work: page.isWork), title: page.title,
        detail: editedByHand, page: page.page),
      in: rows
    )
    return try Check.answer(page)
  }

  static let deletePage = MutationFunction(name: HarmonyMutationName.memoryPageDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(MemoryPageTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    let key = MemoryPageRecord.Key(owner: owner, page: target.page)
    guard let page = try await rows.find(key) else { return .bool(true) }
    guard !page.isBotList else { throw FunctionFailure.refused("This page is your Bot's, so it can't be deleted. You can edit it.") }
    try await rows.remove(key)
    try await appendHistory(
      MemoryHistoryRecord(
        owner: owner, entry: 0, at: target.at ?? page.updated, kind: MemoryHistoryRecord.pageKind(work: page.isWork),
        title: page.title,
        detail: deletedByHand, page: page.page),
      in: rows)
    return .bool(true)
  }

  /// Appends `history` to the trail under the next entry number; its own
  /// `entry` is ignored.
  public static func appendHistory(_ history: MemoryHistoryRecord, in rows: HarmonyRows) async throws {
    let last = try await rows.all(
      MemoryHistoryRecord.self, where: [.equals("owner", history.owner)],
      orderedBy: [Order(column: "entry", direction: .descending)], limit: 1
    ).first
    var entry = history
    entry.entry = (last?.entry ?? -1) + 1
    try await rows.save(entry)
  }
}
