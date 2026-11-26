import Foundation

@testable import HarmonyMigration

/// A V1 `.harmony` directory with every kind of record, damaged lines, a torn tail, repeated records, a branch,
/// tool messages, a stuck streaming message, attachments, memory, pages and settings.
///
/// The root store belongs to `owner`; `users/user_b` is a second account.
struct V1Fixture {
  static let owner = "user_owner"
  static let other = "user_b"

  // Projects.
  static let local = "00000000-0000-4000-8000-0000000000a1"
  static let work = "00000000-0000-4000-8000-0000000000a2"
  static let research = "00000000-0000-4000-8000-0000000000a3"
  static let retired = "00000000-0000-4000-8000-0000000000a4"
  // Conversations.
  static let branching = "00000000-0000-4000-8000-0000000000c1"
  static let tools = "00000000-0000-4000-8000-0000000000c2"
  static let stuck = "00000000-0000-4000-8000-0000000000c3"
  static let deleted = "00000000-0000-4000-8000-0000000000c4"
  static let empty = "00000000-0000-4000-8000-0000000000c5"
  static let orphanThread = "00000000-0000-4000-8000-0000000000cf"
  // Files.
  static let uploaded = "00000000-0000-4000-8000-0000000000f1"
  static let derived = "00000000-0000-4000-8000-0000000000f2"
  static let libraryText = "00000000-0000-4000-8000-0000000000f3"
  static let bytesMissing = "00000000-0000-4000-8000-0000000000f4"
  static let attachmentMissing = "00000000-0000-4000-8000-0000000000f6"
  static let orphanBlob = "00000000-0000-4000-8000-0000000000f9"

  /// The bytes of the uploaded blob: several chunks long.
  static let uploadedBytes = Data((0..<700_000).map { UInt8($0 % 251) })
  static let derivedBytes = Data("derived bytes".utf8)
  static let libraryBytes = Data("a library text".utf8)

  /// The `.harmony` directory.
  let root: URL

  var store: URL { root.appending(path: "store", directoryHint: .isDirectory) }
  var userStore: URL { root.appending(path: "users/\(Self.other)", directoryHint: .isDirectory) }

  /// Writes the fixture under `root`.
  init(at root: URL) throws {
    self.root = root
    try writeRootStore()
    try writeUserStore()
  }

  private func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }

  private func project(_ id: String, _ name: String, instructions: String = "", archived: Bool = false, updated: Int = 100) -> String {
    LegacyText.line(
      LegacyText.object(
        "Project",
        [
          "id": LegacyText.quote(id), "name": LegacyText.quote(name), "instructions": LegacyText.quote(instructions),
          "created": "10", "updated": "\(updated)", "archived": "\(archived)",
        ]))
  }

  private func page(_ id: String, project: String, title: String, parent: String = "", order: String, blocks: String) -> String {
    LegacyText.line(
      LegacyText.object(
        "Page",
        [
          "id": LegacyText.quote(id), "project": LegacyText.quote(project), "parent": LegacyText.quote(parent),
          "title": LegacyText.quote(title), "icon": LegacyText.quote(parent.isEmpty ? "book" : ""), "section": LegacyText.quote(""),
          "blocks": LegacyText.quote(blocks), "order": order, "created": "11", "updated": "12",
        ]))
  }

  private func conversation(
    _ id: String, project: String, title: String, provider: String = "anthropic", model: String = "claude-x",
    reasoning: String = "", leaf: String = "", updated: Int, readAt: Int = 0, lastReply: Int = 0, pinned: Int = 0, archived: Int = 0
  ) -> String {
    LegacyText.line(
      LegacyText.object(
        "Conversation",
        [
          "id": LegacyText.quote(id), "project": LegacyText.quote(project), "title": LegacyText.quote(title),
          "provider": LegacyText.quote(provider), "model": LegacyText.quote(model), "reasoning": LegacyText.quote(reasoning),
          "leaf": LegacyText.quote(leaf), "created": "20", "updated": "\(updated)", "read_at": "\(readAt)",
          "last_reply_at": "\(lastReply)", "pinned_at": "\(pinned)", "archived_at": "\(archived)",
        ]))
  }

  private func fileSetting(_ id: String, name: String, mime: String, size: Int, conversation: String = "", workspace: String = "", message: String? = nil, source: String? = nil) -> String {
    var fields: [String: String] = [
      "filename": LegacyText.quote(name), "mime": LegacyText.quote(mime), "size": "\(size)", "created": "30",
      "conversation": LegacyText.quote(conversation), "workspace": LegacyText.quote(workspace),
    ]
    if let message { fields["message"] = LegacyText.quote(message) }
    if let source { fields["source"] = LegacyText.quote(source) }
    let ordered = ["filename", "mime", "size", "created", "conversation", "workspace", "message", "source"].compactMap { key in
      fields[key].map { "\(key): \($0)" }
    }
    return LegacyText.setting("file.\(id)", "File { " + ordered.joined(separator: ", ") + " }")
  }

  private func writeRootStore() throws {
    // projects.kten: a repeated Project (the last wins), a deleted project, pages (one deleted), a damaged line.
    var projects = ""
    projects += project(Self.local, "Local")
    projects += project(Self.work, "Work")
    projects += project(Self.research, "Research", instructions: "Find out why the sky is blue.", archived: false, updated: 100)
    projects += project(Self.retired, "Old")
    projects += project(Self.research, "Research", instructions: "Find out why the sky is blue.", archived: true, updated: 200)
    projects += LegacyText.line(LegacyText.object("ProjectDeleted", ["id": LegacyText.quote(Self.retired)]))
    projects += page("p-1", project: Self.research, title: "Notes", order: "1.5", blocks: "[{\"type\":\"p\",\"text\":\"Rayleigh\"}]")
    projects += page("p-2", project: Self.research, title: "Draft", parent: "p-1", order: "2.0", blocks: "[]")
    projects += page("p-3", project: Self.research, title: "Scrap", order: "3.0", blocks: "[]")
    projects += LegacyText.line(LegacyText.object("PageDeleted", ["id": LegacyText.quote("p-3")]))
    projects += "deadbeef Project { id: \"damaged\" }\n"
    try write(projects, to: store.appending(path: "projects.kten"))

    // conversations.kten: earlier versions first, a deleted conversation, a torn tail.
    var index = ""
    index += conversation(Self.branching, project: Self.local, title: "Old title", updated: 150)
    index += conversation(Self.tools, project: Self.work, title: "Tools", leaf: "tool-a2", updated: 400)
    index += conversation(Self.stuck, project: Self.research, title: "Stuck", leaf: "stuck-a1", updated: 500, readAt: 450, lastReply: 480, archived: 600)
    index += conversation(Self.deleted, project: Self.local, title: "Gone", updated: 160)
    index += conversation(Self.empty, project: Self.local, title: "Empty", provider: "", model: "", updated: 170)
    index += conversation(
      Self.branching, project: Self.local, title: "Branches", reasoning: "high", leaf: "b-a2", updated: 300, readAt: 250,
      lastReply: 290, pinned: 280)
    index += LegacyText.line(LegacyText.object("ConversationDeleted", ["id": LegacyText.quote(Self.deleted)]))
    index += "this is not a record\n"
    index += "0000000"  // torn tail: no newline
    try write(index, to: store.appending(path: "conversations.kten"))

    // conversations/<id>.kten
    var branching = ""
    branching += LegacyText.message("b-u1", role: "User", created: 21, content: "Why is the sky blue?")
    branching += LegacyText.message(
      "b-a1", parent: "b-u1", role: "Assistant", model: "claude-x", created: 22,
      outputs: [
        LegacyText.reasonOutput("Thinking about scattering.", signature: "sig-1", origin: "responses", full: true),
        LegacyText.textOutput("Because of Rayleigh scattering.", phase: "final_answer"),
        LegacyText.textOutput("Second paragraph."),
      ])
    branching += LegacyText.message("b-u2", parent: "b-a1", role: "User", created: 23, content: "And at sunset?")
    branching += LegacyText.message("b-u2e", parent: "b-a1", role: "User", created: 24, content: "And at sunset, with line\nbreaks \"quoted\"?")
    branching += LegacyText.message("b-a2", parent: "b-u2e", role: "Assistant", model: "claude-x", created: 25, outputs: [LegacyText.textOutput("Longer path.")])
    // The same message again, later: the last record wins.
    branching += LegacyText.message("b-u1", role: "User", created: 21, content: "Why is the sky blue? (edited)")
    branching += "00000000 garbage\n"
    try write(branching, to: store.appending(path: "conversations/\(Self.branching).kten"))

    var tools = ""
    tools += LegacyText.message("tool-u1", role: "User", created: 31, content: "List the files.")
    tools += LegacyText.message(
      "tool-a1", parent: "tool-u1", role: "Assistant", model: "claude-y", created: 32,
      outputs: [
        LegacyText.reasonOutput("I should look.", signature: ""),
        LegacyText.textOutput("Looking."),
        LegacyText.callOutput("call-1", name: "list_files", input: "{\"path\":\".\"}"),
        LegacyText.callOutput("call-2", name: "read_file", input: "{\"path\":\"x\"}"),
        LegacyText.callOutput("call-3", name: "stat", input: "{}"),
      ])
    tools += LegacyText.message(
      "tool-t1", parent: "tool-a1", role: "Tool", created: 33,
      results: [
        LegacyText.result("call-1", name: "list_files", output: "a.txt\nb.txt"),
        LegacyText.result("call-2", name: "read_file", error: "no such file", failed: true),
        LegacyText.result("call-9", name: "nothing", output: "matches no call"),
      ])
    tools += LegacyText.message("tool-a2", parent: "tool-t1", role: "Assistant", model: "claude-y", created: 34, outputs: [LegacyText.textOutput("Two files.")])
    tools += LegacyText.message("tool-t2", parent: "missing-parent", role: "Tool", created: 35, results: [LegacyText.result("c", name: "n")])
    tools += LegacyText.message("tool-s1", parent: "missing-parent", role: "System", created: 36, content: "A system note.")
    try write(tools, to: store.appending(path: "conversations/\(Self.tools).kten"))

    var stuck = ""
    stuck += LegacyText.message(
      "stuck-u1", role: "User", created: 41, content: "Look at these.",
      attachments: [
        LegacyText.attachment(Self.uploaded, filename: "photo.png", mime: "image/png", size: Self.uploadedBytes.count),
        LegacyText.attachment(Self.derived, filename: "notes.txt", mime: "text/plain", size: Self.derivedBytes.count),
        LegacyText.attachment(Self.attachmentMissing, filename: "lost.pdf", mime: "application/pdf", size: 5),
      ])
    stuck += LegacyText.message(
      "stuck-a1", parent: "stuck-u1", role: "Assistant", status: "Streaming", model: "claude-z", created: 42,
      outputs: [LegacyText.textOutput("Half of an ans")])
    stuck += LegacyText.message("stuck-u2", parent: "stuck-a1", role: "User", created: 43, content: "Stop.")
    stuck += LegacyText.message("stuck-a2", parent: "stuck-u2", role: "Assistant", status: "Stopped", created: 44, outputs: [LegacyText.textOutput("Stopp")])
    stuck += LegacyText.message("stuck-a3", parent: "stuck-u2", role: "Assistant", status: "Failed", created: 45, outputs: [LegacyText.textOutput("Failed one")])
    try write(stuck, to: store.appending(path: "conversations/\(Self.stuck).kten"))
    try write(LegacyText.message("o-1", role: "User", created: 1, content: "orphan"), to: store.appending(path: "conversations/\(Self.orphanThread).kten"))

    // memory.kten
    var memory = ""
    memory += LegacyText.line(LegacyText.object("Memory", ["id": LegacyText.quote("mem-1"), "text": LegacyText.quote("Likes tea"), "reason": LegacyText.quote("said so"), "source": LegacyText.quote("manual"), "durability": LegacyText.quote("long_term"), "created": "50"]))
    memory += LegacyText.line(LegacyText.object("Memory", ["id": LegacyText.quote("mem-2"), "text": LegacyText.quote("Lives in Oslo"), "reason": LegacyText.quote(""), "source": LegacyText.quote(Self.branching), "durability": LegacyText.quote(""), "created": "51"]))
    memory += LegacyText.line(LegacyText.object("Memory", ["id": LegacyText.quote("mem-3"), "text": LegacyText.quote("Deleted"), "created": "52"]))
    memory += LegacyText.line(LegacyText.object("MemoryDeleted", ["id": LegacyText.quote("mem-3")]))
    memory += LegacyText.line(LegacyText.object("Memory", ["id": LegacyText.quote("mem-4"), "text": LegacyText.quote("Waited for approval"), "status": ".Rejected", "created": "53"]))
    memory += LegacyText.line(LegacyText.object("MemoryPage", ["id": LegacyText.quote("garden"), "title": LegacyText.quote("Garden"), "summary": LegacyText.quote("Plants"), "content": LegacyText.quote("Tomatoes\nand beans."), "created": "54", "updated": "55"]))
    try write(memory, to: store.appending(path: "memory.kten"))

    // settings.kten
    let route = { (provider: String, model: String) in LegacyText.object("Route", ["provider": LegacyText.quote(provider), "model": LegacyText.quote(model)]) }
    var settings = ""
    settings += LegacyText.setting("memory.document", LegacyText.object("Document", ["document": LegacyText.quote("old profile"), "version": "1", "manual_edited_at": "0", "updated_at": "60"]))
    settings += LegacyText.setting("memory.document", LegacyText.object("Document", ["document": LegacyText.quote("# Profile\nLikes tea."), "version": "2", "manual_edited_at": "70", "updated_at": "71"]))
    settings += LegacyText.setting("memory.history", LegacyText.list([
      LegacyText.object("MemoryEdit", ["at": "61", "kind": LegacyText.quote("profile"), "title": LegacyText.quote(""), "detail": LegacyText.quote("Edited the document by hand.")]),
      LegacyText.object("MemoryEdit", ["at": "62", "kind": LegacyText.quote("page"), "title": LegacyText.quote("Garden"), "detail": LegacyText.quote("Created the page by hand.")]),
    ]))
    settings += LegacyText.setting("memory.backfill", LegacyText.object("Backfill", ["status": LegacyText.quote("completed"), "processed": "12", "added": "3", "error": LegacyText.quote(""), "updated": "80"]))
    settings += LegacyText.setting("preferences", LegacyText.object("Preferences", ["content": LegacyText.quote("Answer briefly."), "updated": "90"]))
    settings += LegacyText.setting("route.chat.home", route("anthropic", "claude-home"))
    settings += LegacyText.setting("reasoning.chat.home", LegacyText.object("Reasoning", ["level": LegacyText.quote("medium")]))
    settings += LegacyText.setting("favorites", LegacyText.list([LegacyText.quote("anthropic:claude-x"), LegacyText.quote("gateway:codex:gpt-9")]))
    settings += LegacyText.setting("favorite.anthropic:claude-x", LegacyText.object("Favorite", ["thinkingVariant": LegacyText.quote("high"), "subtitle": LegacyText.quote("Daily")]))
    settings += LegacyText.setting("favorite.stray:model", LegacyText.object("Favorite", ["thinkingVariant": LegacyText.quote(""), "subtitle": LegacyText.quote("")]))
    settings += LegacyText.setting("route.chat.\(Self.research)", route("openai", "gpt-r"))
    settings += LegacyText.setting("route.title.\(Self.local)", route("openai", "gpt-title"))
    settings += LegacyText.setting("route.memory.\(Self.local)", route("openai", "gpt-memory"))
    settings += LegacyText.setting("route.fallback.\(Self.local)", route("", ""))
    settings += LegacyText.setting("route.title.\(Self.retired)", route("openai", "gpt-gone"))
    settings += LegacyText.setting("work.project", LegacyText.object("WorkProject", ["id": LegacyText.quote(Self.work)]))
    settings += LegacyText.setting("work.folders", LegacyText.list([
      LegacyText.object("WorkFolder", ["id": LegacyText.quote("wf-1"), "path": LegacyText.quote("/srv/app"), "device": LegacyText.quote("")]),
      LegacyText.object("WorkFolder", ["id": LegacyText.quote("wf-2"), "path": LegacyText.quote("/Users/p/code"), "device": LegacyText.quote("laptop")]),
      LegacyText.object("WorkFolder", ["id": LegacyText.quote(""), "path": LegacyText.quote("/nowhere"), "device": LegacyText.quote("")]),
    ]))
    settings += LegacyText.setting("work.folder.\(Self.tools)", LegacyText.object("WorkFolder", ["path": LegacyText.quote("/srv/app")]))
    settings += LegacyText.setting("context.\(Self.tools)", LegacyText.object("ContextUsage", ["prompt": "1200", "output": "300", "provider": LegacyText.quote("anthropic"), "model": LegacyText.quote("claude-y"), "at": "401"]))
    settings += LegacyText.setting("state.\(Self.research)", LegacyText.object("Document", ["document": LegacyText.quote("Goal: sky."), "version": "3", "manual_edited_at": "0", "updated_at": "99"]))
    settings += fileSetting(Self.uploaded, name: "photo.png", mime: "image/png", size: Self.uploadedBytes.count, conversation: Self.stuck, workspace: Self.research, message: "stuck-u1")
    settings += fileSetting(Self.libraryText, name: "A library text.txt", mime: "text/plain", size: Self.libraryBytes.count, source: "chatgpt")
    settings += fileSetting(Self.bytesMissing, name: "ghost.bin", mime: "application/octet-stream", size: 9, conversation: Self.branching, workspace: Self.local)
    settings += LegacyText.setting("account.\(Self.owner)", LegacyText.object("Account", ["tier": LegacyText.quote("owner"), "grants": LegacyText.list([]), "revokes": LegacyText.list([]), "boost": "100", "created": "5", "blocked": "0", "enforce": "0"]))
    settings += LegacyText.setting("account.\(Self.other)", LegacyText.object("Account", ["tier": LegacyText.quote("tier1"), "grants": LegacyText.list([LegacyText.quote("web"), LegacyText.quote("com.harmony.ai.voice")]), "revokes": LegacyText.list([LegacyText.quote("com.harmony.ai.work")]), "boost": "150", "created": "6", "blocked": "1", "enforce": "1"]))
    settings += LegacyText.setting("usage.\(Self.other)", LegacyText.object("Usage", ["five_hour_start": "1000", "five_hour_used": "250000", "weekly_start": "900", "weekly_used": "700000"]))
    settings += LegacyText.setting("spend.\(Self.other)", LegacyText.object("Spend", ["month_start": "800", "month_used": "5", "total": "99"]))
    settings += LegacyText.setting("usage.nobody", LegacyText.object("Usage", ["five_hour_start": "1"]))
    settings += LegacyText.setting("tier.pro", LegacyText.object("Tier", ["name": LegacyText.quote("Pro+"), "five_hour": "111", "weekly": "222", "entitlements": LegacyText.list([LegacyText.quote("com.harmony.ai.web")]), "storage": "5000"]))
    settings += LegacyText.setting("tier.free", LegacyText.object("Tier", [:]))
    settings += LegacyText.setting("default_model", route("openai", "gpt-default"))
    settings += LegacyText.setting("default_model.owner", route("anthropic", "claude-owner"))
    settings += LegacyText.setting("default_model.background.pro", route("openai", "gpt-bg"))
    settings += LegacyText.setting("artifact.a1", LegacyText.object("Artifact", ["title": LegacyText.quote("Unmigrated")]))
    settings += LegacyText.setting("scratch", LegacyText.quote("removed below"))
    settings += LegacyText.removal("scratch")
    settings += "ffffffff Setting { key: \"damaged\" }\n"
    try write(settings, to: store.appending(path: "settings.kten"))

    // files/
    try FileManager.default.createDirectory(at: store.appending(path: "files"), withIntermediateDirectories: true)
    try Self.uploadedBytes.write(to: store.appending(path: "files/\(Self.uploaded)"))
    try Self.derivedBytes.write(to: store.appending(path: "files/\(Self.derived)"))
    try Self.libraryBytes.write(to: store.appending(path: "files/\(Self.libraryText)"))
    try Data("nobody refers to me".utf8).write(to: store.appending(path: "files/\(Self.orphanBlob)"))
    try Data("half".utf8).write(to: store.appending(path: "files/00000000-0000-4000-8000-0000000000e1.partial"))
    // Not read by the migration.
    try write("ignored", to: store.appending(path: "trash/\(Self.deleted).kten"))
    try write("png", to: store.appending(path: "icons/a.png"))
  }

  private func writeUserStore() throws {
    let local = "00000000-0000-4000-8000-0000000000b1"
    let chat = "00000000-0000-4000-8000-0000000000b2"
    try write(project(local, "Local"), to: userStore.appending(path: "projects.kten"))
    try write(conversation(chat, project: local, title: "Hi", provider: "openai", model: "gpt-b", leaf: "ub-a1", updated: 70, readAt: 80, lastReply: 70), to: userStore.appending(path: "conversations.kten"))
    try write(
      LegacyText.message("ub-u1", role: "User", created: 60, content: "Hello")
        + LegacyText.message("ub-a1", parent: "ub-u1", role: "Assistant", model: "gpt-b", created: 61, outputs: [LegacyText.textOutput("Hi!")]),
      to: userStore.appending(path: "conversations/\(chat).kten"))
    try write(LegacyText.setting("preferences", LegacyText.object("Preferences", ["content": LegacyText.quote("Be kind."), "updated": "5"])), to: userStore.appending(path: "settings.kten"))
  }
}
