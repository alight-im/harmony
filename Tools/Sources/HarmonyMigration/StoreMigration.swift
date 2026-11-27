import Foundation
import HarmonyCore

/// Walks one V1 store and hands everything it holds, as V2 rows and blobs, to a sink.
///
/// The walk streams: conversations are read and folded one at a time, so memory use is
/// bounded by the largest conversation and the settings, never by the store.
struct StoreMigration<Sink: MigrationSink> {
  let store: LegacyStore
  /// The account the store belongs to.
  let owner: String
  /// True for the owner's own store, which also holds the server-wide settings (accounts, plans, default models).
  let isRoot: Bool
  let sink: Sink
  let report: MigrationReport

  /// Walks the store: settings, projects, conversations with their messages, files, memory, and, for the root store, accounts.
  func run() async throws {
    var consumed: Set<String> = []
    let settings = try await store.settings(report: report)
    let (projects, pages) = try await store.projects(report: report)
    let conversations = try await store.conversations(report: report)
    let (memories, memoryPages) = try await store.memory(report: report)

    let mapped = ProjectMapper.map(owner: owner, projects: projects, settings: settings, consumed: &consumed)
    let projectIDs = Set(projects.map(\.id))
    for record in mapped.projects { try await emit(record) }
    for record in try PageMapper.map(owner: owner, pages: pages, projects: mapped) { try await emit(record) }

    try await migratePreferences(settings: settings, local: mapped.local, consumed: &consumed)
    let folders = WorkFolderMapper.map(owner: owner, settings: settings, consumed: &consumed)
    for position in folders.skipped {
      await report.count("skipped.work-folders")
      await report.issue(.skipped, "\(owner)/settings/work.folders[\(position)]", "work folder has no id")
    }
    for record in folders.records { try await emit(record) }

    for record in MemoryMapper.facts(owner: owner, memories: memories) { try await emit(record) }
    for record in MemoryMapper.pages(owner: owner, pages: memoryPages) { try await emit(record) }
    if let record = MemoryMapper.document(owner: owner, settings: settings, consumed: &consumed) { try await emit(record) }
    for record in MemoryMapper.history(owner: owner, settings: settings, consumed: &consumed) { try await emit(record) }

    let blobs = try await availableBlobs()
    var fileIDs: Set<String> = []
    var blobIDs: Set<String> = []
    try await migrateFiles(settings: settings, blobs: blobs, consumed: &consumed, fileIDs: &fileIDs, blobIDs: &blobIDs)
    try await migrateConversations(
      conversations, projects: mapped, known: projectIDs, settings: settings, blobs: blobs, consumed: &consumed, fileIDs: &fileIDs, blobIDs: &blobIDs)

    if isRoot {
      for record in AccountMapper.accounts(settings: settings, consumed: &consumed) { try await emit(record) }
      for record in AccountMapper.plans(settings: settings, consumed: &consumed) { try await emit(record) }
      for record in AccountMapper.defaultModels(settings: settings, consumed: &consumed) { try await emit(record) }
    }

    try await transferBlobs(blobIDs)
    await reportOrphanBlobs(blobs.subtracting(blobIDs))
    await reportUnmigratedSettings(settings, consumed: consumed)
  }

  private func emit<Record: HarmonyRecord & Equatable>(_ record: Record) async throws {
    await report.count(Record.table.name)
    try await sink.accept(record)
  }

  private func migratePreferences(settings: LegacySettings, local: String?, consumed: inout Set<String>) async throws {
    let result = PreferencesMapper.map(owner: owner, settings: settings, local: local, consumed: &consumed)
    for key in result.malformedFavorites {
      await report.count("warnings.malformed-favorites")
      await report.issue(.warning, "\(owner)/settings/favorites", "favorite \(key) has no provider:model form; its provider is left empty")
    }
    for key in result.strayPresets {
      await report.count("skipped.stray-favorite-presets")
      await report.issue(.skipped, "\(owner)/settings/\(key)", "favorite preset of a model that is not in the favorites list")
      consumed.insert(key)
    }
    if let record = result.record { try await emit(record) }
  }

  /// The names in `files/` that can be blobs: valid ids, not leftovers of an unfinished import.
  private func availableBlobs() async throws -> Set<String> {
    var names: Set<String> = []
    for name in try store.blobNames() {
      if name.hasSuffix(".partial") {
        await report.count("skipped.partial-blobs")
        await report.issue(.skipped, "\(store.label)/files/\(name)", "unfinished upload left by V1")
      } else if LegacyID.isValid(name) {
        names.insert(name)
      } else {
        await report.count("skipped.invalid-blob-names")
        await report.issue(.skipped, "\(store.label)/files/\(name)", "not a valid file id")
      }
    }
    return names
  }

  private func migrateFiles(
    settings: LegacySettings,
    blobs: Set<String>,
    consumed: inout Set<String>,
    fileIDs: inout Set<String>,
    blobIDs: inout Set<String>
  ) async throws {
    for key in settings.keys(withPrefix: "file.") {
      let id = String(key.dropFirst("file.".count))
      guard let setting = settings[key] else { continue }
      consumed.insert(key)
      var location: String?
      if blobs.contains(id) {
        location = try FileKey.file(owner: owner, file: id).text
        blobIDs.insert(id)
      } else {
        await report.count("warnings.file-bytes-missing")
        await report.issue(.warning, "\(owner)/settings/\(key)", "file \(setting.text("filename")) has no bytes in files/; its location is empty")
      }
      fileIDs.insert(id)
      try await emit(FileRecordMapper.map(owner: owner, id: id, setting: setting, location: location))
    }
  }

  private func migrateConversations(
    _ conversations: [LegacyConversation],
    projects: ProjectMapper.Result,
    known: Set<String>,
    settings: LegacySettings,
    blobs: Set<String>,
    consumed: inout Set<String>,
    fileIDs: inout Set<String>,
    blobIDs: inout Set<String>
  ) async throws {
    for conversation in conversations {
      guard LegacyID.isValid(conversation.id) else {
        await report.count("skipped.invalid-conversation-ids")
        await report.issue(.skipped, "\(store.label)/conversations.kten", "conversation id \(conversation.id) is not a valid id; conversation skipped")
        continue
      }
      if !known.contains(conversation.project) {
        await report.count("warnings.conversations-without-project")
        await report.issue(.warning, "\(owner)/conversations/\(conversation.id)", "project \(conversation.project) does not exist; the conversation is in no project")
      }
      let thread = try await store.thread(of: conversation.id, report: report)
      if thread == nil { await report.count("conversations.without-thread-file") }
      let folded = try await MessageFolding.fold(thread: thread ?? [], conversation: conversation, owner: owner, blobs: blobs, report: report)

      let folderKey = "work.folder.\(conversation.id)"
      let contextKey = "context.\(conversation.id)"
      for key in [folderKey, contextKey] where settings[key] != nil { consumed.insert(key) }
      try await emit(
        ConversationMapper.map(
          owner: owner, conversation: conversation, project: projects.project(conversation.project),
          kind: conversation.project == projects.work ? .work : .chat,
          leaf: folded.leaf, folder: ConversationMapper.folder(setting: settings[folderKey])))
      for message in folded.messages { try await emit(message) }
      if let context = ConversationMapper.context(owner: owner, conversation: conversation.id, setting: settings[contextKey]) {
        try await emit(context)
      }

      for use in folded.attachments where !fileIDs.contains(use.attachment.id) {
        var location: String?
        if blobs.contains(use.attachment.id) {
          location = try FileKey.file(owner: owner, file: use.attachment.id).text
          blobIDs.insert(use.attachment.id)
        }
        fileIDs.insert(use.attachment.id)
        await report.count("files.derived-from-attachments")
        try await emit(FileRecordMapper.derive(owner: owner, use: use, conversation: conversation, location: location))
      }
    }
    let known = Set(conversations.map(\.id))
    for id in try store.threadIDs() where !known.contains(id) {
      await report.count("skipped.orphan-threads")
      await report.issue(.skipped, "\(store.label)/conversations/\(id).kten", "thread file of a conversation that is not in the index; left in the backup only")
    }
  }

  private func transferBlobs(_ ids: Set<String>) async throws {
    for id in ids.sorted() {
      let url = store.blobURL(of: id)
      let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
      let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
      try await sink.accept(blob: BlobSource(url: url, size: size, label: "\(store.label)/files/\(id)"), key: FileKey.file(owner: owner, file: id))
      await report.count("blobs")
      await report.count("blob-bytes", by: Int(size))
    }
  }

  private func reportOrphanBlobs(_ names: Set<String>) async {
    for name in names.sorted() {
      await report.count("skipped.orphan-blobs")
      await report.issue(.skipped, "\(store.label)/files/\(name)", "blob that no file setting or message refers to; left in the backup only")
    }
  }

  private func reportUnmigratedSettings(_ settings: LegacySettings, consumed: Set<String>) async {
    for key in settings.values.keys.sorted() {
      if consumed.contains(key) {
        await report.count("settings.migrated")
      } else {
        await report.count("skipped.settings")
        await report.issue(.skipped, "\(owner)/settings/\(key)", "setting has no V2 table; left in the backup only")
      }
    }
  }
}
