import Foundation
import HarmonyCore
import KwiftDB

/// The person's pages as a reply's model sees them: XML in and out
/// (docs/PAGES.md, Operations). Reads come from this instance's copy;
/// writes go through the leader's `harmony-page-write`. A refused write
/// answers the model with why, and the reply goes on.
struct PageTools: Sendable {
  let owner: String
  let database: Database
  let server: SyncServer
  var now: @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }

  var tools: [any AnyAgentTool] {
    [
      AgentTool<PageListInput, String>(name: "page_list") { _ in PageXML.outline(of: try await pages()) },
      AgentTool<PageReadInput, String>(name: "page_read") { input in try await read(input.page) },
      AgentTool<PageXMLInput, String>(name: "page_create") { input in try await create(input.xml) },
      AgentTool<PageXMLInput, String>(name: "page_update") { input in try await update(input.xml) },
    ]
  }

  /// Every page of the person.
  func pages() async throws -> [PageRecord] {
    let owner = owner
    return try await WorkerReads.read(database) { rows in
      try await rows.all(PageRecord.self, where: [.equals("owner", owner)])
    }
  }

  /// The page's XML, or the page list when there is no such page.
  func read(_ id: String) async throws -> String {
    let all = try await pages()
    guard let page = all.first(where: { $0.page == id }) else {
      return "There is no page \(id). The pages:\n" + PageXML.outline(of: all)
    }
    return PageXML.document(for: page)
  }

  /// Adds the page `xml` describes; answers its id or why it was refused.
  func create(_ xml: String) async throws -> String {
    let draft: PageDraft
    do { draft = try PageXML.draft(from: xml) } catch { return error.description }
    let all = try await pages()
    let id = draft.id ?? UUID().uuidString.lowercased()
    guard !all.contains(where: { $0.page == id }) else {
      return "A page \(id) already exists; update it with page_update instead."
    }
    let order = draft.order ?? ((all.filter { $0.parent == draft.parent }.map(\.order).max() ?? 0) + 1)
    return try await write(PageSave(
      page: id, parent: draft.parent, title: draft.title, icon: draft.icon, section: draft.section,
      blocks: draft.blocks, order: order, project: draft.project, at: now())) { page in
      "Created page \(page.page) (version \(page.version))."
    }
  }

  /// Replaces the page `xml` names; answers its new version or why it was
  /// refused.
  func update(_ xml: String) async throws -> String {
    let draft: PageDraft
    do { draft = try PageXML.draft(from: xml) } catch { return error.description }
    guard let id = draft.id else { return "The page XML needs the id of the page to update." }
    guard let existing = try await pages().first(where: { $0.page == id }) else {
      return "There is no page \(id); create it with page_create instead."
    }
    return try await write(PageSave(
      page: id, parent: draft.parent, title: draft.title, icon: draft.icon, section: draft.section,
      blocks: draft.blocks, order: draft.order ?? existing.order, project: draft.project,
      expectedVersion: draft.version, at: now())) { page in
      "Updated page \(page.page) to version \(page.version)."
    }
  }

  private func write(_ save: PageSave, answer: (PageRecord) -> String) async throws -> String {
    let page: PageRecord
    do {
      page = try await server.call(.pageWrite, PageWrite(owner: owner, save: save), answer: PageRecord.self)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      return "The page was not saved: \(error)"
    }
    return answer(page)
  }
}
