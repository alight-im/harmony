import Foundation

/// A V1 store directory, opened read-only.
///
/// Layout (`Core/include/harmony/store.h`): `projects.kten`, `conversations.kten`,
/// `conversations/<id>.kten`, `memory.kten`, `settings.kten`, `files/<id>`.
/// Nothing here creates, locks, truncates or renames anything; `trash/` and
/// `icons/` are not looked at.
struct LegacyStore: Sendable {
  let directory: URL
  /// Names the store in reports, such as `store` or `users/user_2abc`.
  let label: String

  init(directory: URL, label: String) {
    self.directory = directory
    self.label = label
  }

  /// The projects and pages in `projects.kten`.
  func projects(report: MigrationReport) async throws -> (projects: [LegacyProject], pages: [LegacyPage]) {
    var projects = OrderedRecords<LegacyProject>()
    var pages = OrderedRecords<LegacyPage>()
    try await LegacyLogFile.forEachRecord(at: directory.appending(path: "projects.kten"), label: "\(label)/projects.kten", report: report) { record in
      let id = record.text("id")
      switch record.tag {
      case "Project": projects.upsert(LegacyProject(record), id: id)
      case "ProjectDeleted": projects.remove(id: id)
      case "Page": pages.upsert(LegacyPage(record), id: id)
      case "PageDeleted": pages.remove(id: id)
      default: break
      }
    }
    return (projects.values, pages.values)
  }

  /// The conversation index in `conversations.kten`.
  func conversations(report: MigrationReport) async throws -> [LegacyConversation] {
    var conversations = OrderedRecords<LegacyConversation>()
    try await LegacyLogFile.forEachRecord(at: directory.appending(path: "conversations.kten"), label: "\(label)/conversations.kten", report: report) { record in
      switch record.tag {
      case "Conversation": conversations.upsert(LegacyConversation(record), id: record.text("id"))
      case "ConversationDeleted": conversations.remove(id: record.text("id"))
      default: break
      }
    }
    return conversations.values
  }

  /// The memories and memory pages in `memory.kten`.
  func memory(report: MigrationReport) async throws -> (memories: [LegacyMemory], pages: [LegacyMemoryPage]) {
    var memories = OrderedRecords<LegacyMemory>()
    var pages = OrderedRecords<LegacyMemoryPage>()
    try await LegacyLogFile.forEachRecord(at: directory.appending(path: "memory.kten"), label: "\(label)/memory.kten", report: report) { record in
      let id = record.text("id")
      switch record.tag {
      case "Memory":
        let memory = LegacyMemory(record)
        // Memories once waited for approval; V1 drops the rejected ones.
        if memory.rejected { memories.remove(id: id) } else { memories.upsert(memory, id: id) }
      case "MemoryDeleted": memories.remove(id: id)
      case "MemoryPage": pages.upsert(LegacyMemoryPage(record), id: id)
      case "MemoryPageDeleted": pages.remove(id: id)
      default: break
      }
    }
    return (memories.values, pages.values)
  }

  /// The settings in `settings.kten`.
  func settings(report: MigrationReport) async throws -> LegacySettings {
    var settings = LegacySettings()
    try await LegacyLogFile.forEachRecord(at: directory.appending(path: "settings.kten"), label: "\(label)/settings.kten", report: report) { record in
      settings.apply(record)
    }
    return settings
  }

  /// The messages of one conversation in the order they were first written, or nil when it has no thread file.
  func thread(of conversation: String, report: MigrationReport) async throws -> [LegacyMessage]? {
    let url = threadURL(of: conversation)
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    var messages = OrderedRecords<LegacyMessage>()
    try await LegacyLogFile.forEachRecord(at: url, label: "\(label)/conversations/\(conversation).kten", report: report) { record in
      guard record.tag == "Message" else { return }
      messages.upsert(LegacyMessage(record), id: record.text("id"))
    }
    return messages.values
  }

  /// The ids of the thread files in `conversations/`, sorted.
  func threadIDs() throws -> [String] {
    try names(in: "conversations").compactMap { $0.hasSuffix(".kten") ? String($0.dropLast(".kten".count)) : nil }
  }

  /// The names in `files/`, sorted: the stored attachment blobs.
  func blobNames() throws -> [String] { try names(in: "files") }

  /// Where the blob `id` is, whether or not it exists.
  func blobURL(of id: String) -> URL { directory.appending(path: "files").appending(path: id) }

  private func threadURL(of conversation: String) -> URL {
    directory.appending(path: "conversations").appending(path: "\(conversation).kten")
  }

  /// The sorted names in `folder`: none when the store has no such folder.
  private func names(in folder: String) throws -> [String] {
    let url = directory.appending(path: folder, directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
  }
}
