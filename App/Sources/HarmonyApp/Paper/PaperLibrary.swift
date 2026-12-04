import Foundation
import HarmonyClient
import HarmonyCore
import Logging
import Observation

/// The account's pages as Paper lists them: the tree, favorites and recents,
/// and the changes made from the tree (PAPER.md, Home).
///
/// One per signed-in account, kept by ``AppModel`` so Paper on the main
/// surface and in a chat's sheet show the same pages.
@MainActor
@Observable
final class PaperLibrary {
  /// The subscription to the pages.
  let model: PagesModel
  private let demand = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))

  func prepare() {
    demand.continuation.yield(())
    demand.continuation.finish()
  }

  func run() async {
    for await _ in demand.stream {
      while !Task.isCancelled {
        await model.run()
        guard !Task.isCancelled else { return }
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
        model.dismissFailure()
      }
    }
  }
  /// How Home orders siblings, kept on this device.
  var sort: PaperSort = PaperSort(rawValue: UserDefaults.standard.string(forKey: "paper.sort") ?? "") ?? .manual {
    didSet { UserDefaults.standard.set(sort.rawValue, forKey: "paper.sort") }
  }
  /// The last failure of a change made from the tree, with its real error.
  var failure: String?

  /// The starred page ids, in the order starred; this device's.
  private(set) var favorites: [String] = []
  /// The page ids opened last on this device, newest first.
  private(set) var recents: [String] = []
  private var preferencesOwner: String?

  let connection: HarmonyConnection
  let minter: Minter
  private static let logger = Logger(label: "harmony.paper")
  private static let recentsKept = 10

  init(connection: HarmonyConnection, minter: Minter) {
    self.connection = connection
    self.minter = minter
    model = PagesModel(connection: connection, minter: minter)
  }

  var pages: [PageRecord] { model.pages }
  var isSynced: Bool { model.isSynced }

  func page(_ id: String) -> PageRecord? { model.pages.first { $0.page == id } }

  /// The pages directly under `parent` (nil: the top, which also holds the
  /// pages whose parent no longer exists), in ``sort`` order.
  func children(of parent: String?) -> [PageRecord] {
    let ids = Set(model.pages.map(\.page))
    let matching = model.pages.filter { page in
      parent == nil ? page.parent.map { !ids.contains($0) } ?? true : page.parent == parent
    }
    return sort.sorted(matching)
  }

  func hasChildren(_ id: String) -> Bool { model.pages.contains { $0.parent == id } }

  /// The ancestors of `id`, the top one first.
  func ancestors(of id: String) -> [PageRecord] {
    var chain: [PageRecord] = []
    var seen: Set<String> = [id]
    var next = page(id)?.parent
    while let parent = next, seen.insert(parent).inserted, let record = page(parent) {
      chain.insert(record, at: 0)
      next = record.parent
    }
    return chain
  }

  /// `id` and every page nested under it.
  func subtree(of id: String) -> Set<String> {
    var result: Set<String> = [id]
    var pending = [id]
    while let next = pending.popLast() {
      for child in model.pages where child.parent == next && result.insert(child.page).inserted {
        pending.append(child.page)
      }
    }
    return result
  }

  // MARK: This device's favorites and recents

  /// Loads favorites and recents for the account that owns the pages.
  func loadPreferences() {
    guard let owner = model.pages.first?.owner, owner != preferencesOwner else { return }
    preferencesOwner = owner
    favorites = UserDefaults.standard.stringArray(forKey: "paper.favorites.\(owner)") ?? []
    recents = UserDefaults.standard.stringArray(forKey: "paper.recents.\(owner)") ?? []
  }

  func isFavorite(_ id: String) -> Bool { favorites.contains(id) }

  func toggleFavorite(_ id: String) {
    if let index = favorites.firstIndex(of: id) { favorites.remove(at: index) } else { favorites.append(id) }
    storePreferences()
  }

  /// Notes that `id` was opened.
  func noteOpened(_ id: String) {
    loadPreferences()
    recents.removeAll { $0 == id }
    recents.insert(id, at: 0)
    recents = Array(recents.prefix(Self.recentsKept))
    storePreferences()
  }

  private func storePreferences() {
    guard let owner = preferencesOwner ?? model.pages.first?.owner else { return }
    UserDefaults.standard.set(favorites, forKey: "paper.favorites.\(owner)")
    UserDefaults.standard.set(recents, forKey: "paper.recents.\(owner)")
  }

  // MARK: Changes from the tree

  /// Creates "Untitled" (or `title`) as the last page under `parent` and
  /// answers its id, or nil when it was refused.
  func createPage(title: String = "Untitled", parent: String? = nil, blocks: [PageBlock] = []) async -> String? {
    let id = minter.id()
    let order = (children(of: parent).map(\.order).max() ?? 0) + 1
    let save = PageSave(page: id, parent: parent, title: title, blocks: blocks, order: order, at: minter.now())
    return await attempt("creating a page") { try await connection.savePage(save) } ? id : nil
  }

  /// Makes "Untitled" as the last page inside `parent` and links it at the
  /// end of `parent`'s blocks, as Notion lists a page's pages inside it
  /// (PAPER.md, Pages inside pages); answers the new page's id, or nil when
  /// it was refused. For a page open in a ``PaperDocument``, use
  /// ``PaperDocument/addPageInside()``, which links it through the editor.
  func createPage(inside parent: PageRecord) async -> String? {
    guard let child = await createPage(parent: parent.page) else { return nil }
    await update(parent) { $0.blocks.append(PageBlock(id: minter.id(), kind: .page, text: child)) }
    return child
  }

  /// Saves `page` changed by `edit`, on the version it was read at.
  func update(_ page: PageRecord, _ edit: (inout PageSave) -> Void) async {
    var save = PageSave(
      page: page.page, parent: page.parent, title: page.title, icon: page.icon, section: page.section,
      blocks: page.blocks, order: page.order, project: page.project, expectedVersion: page.version, at: minter.now())
    edit(&save)
    _ = await attempt("saving \"\(page.title)\"") { try await connection.savePage(save) }
  }

  func rename(_ page: PageRecord, to title: String) async {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    await update(page) { $0.title = trimmed.isEmpty ? "Untitled" : trimmed }
  }

  func setIcon(_ page: PageRecord, to icon: String?) async {
    await update(page) { $0.icon = icon }
  }

  /// Copies `page` (its fields and blocks, not the pages inside it) next to
  /// it and answers the copy's id.
  func duplicate(_ page: PageRecord) async -> String? {
    let id = minter.id()
    let siblings = children(of: page.parent).filter { $0.order > page.order }.map(\.order)
    let order = siblings.min().map { (page.order + $0) / 2 } ?? page.order + 1
    let save = PageSave(
      page: id, parent: page.parent, title: "\(page.title) copy", icon: page.icon, section: page.section,
      blocks: page.blocks, order: order, project: page.project, at: minter.now())
    return await attempt("duplicating \"\(page.title)\"") { try await connection.savePage(save) } ? id : nil
  }

  /// Deletes `page`; the pages inside it move to the top (docs/PAGES.md,
  /// Operations).
  func delete(_ page: PageRecord) async {
    let deleted = await attempt("deleting \"\(page.title)\"") {
      try await connection.deletePage(PageTarget(page: page.page, at: minter.now()))
    }
    guard deleted else { return }
    favorites.removeAll { $0 == page.page }
    recents.removeAll { $0 == page.page }
    storePreferences()
  }

  /// Where `page` lands when it moves: inside `parent` after its children,
  /// or before `sibling` among the siblings. Nil when that would put it
  /// inside itself.
  func place(
    for page: String, inside parent: String?, before sibling: String? = nil
  ) -> (parent: String?, order: Double)? {
    if let parent, subtree(of: page).contains(parent) { return nil }
    let siblings = children(of: parent).filter { $0.page != page }.sorted { $0.order < $1.order }
    guard let sibling, let index = siblings.firstIndex(where: { $0.page == sibling }) else {
      return (parent, (siblings.last?.order ?? 0) + 1)
    }
    let after = siblings[index].order
    let before = index > 0 ? siblings[index - 1].order : after - 2
    return (parent, (before + after) / 2)
  }

  /// Moves `page` inside `parent` (nil: the top), before `sibling` when given.
  func move(_ pageID: String, inside parent: String?, before sibling: String? = nil) async {
    guard let page = page(pageID), let place = place(for: pageID, inside: parent, before: sibling) else { return }
    await update(page) {
      $0.parent = place.parent
      $0.order = place.order
    }
  }

  private func attempt(_ what: String, _ action: () async throws -> Void) async -> Bool {
    do {
      try await action()
      return true
    } catch is CancellationError {
      Self.logger.notice("\(what) stopped: cancelled")
      return false
    } catch {
      Self.logger.warning("\(what) failed", metadata: ["error": "\(error)"])
      failure = "\(what.prefix(1).uppercased())\(what.dropFirst()) failed: \(explain(error))"
      return false
    }
  }
}
