import AlightPaperKit
import HarmonyCore
import Observation

/// The account's pages (docs/PAGES.md), which Paper shows, kept in order.
///
/// Run it from the view's task; it keeps the subscription until cancelled.
@MainActor
@Observable
public final class PagesModel {
  /// The pages, ascending by `order`.
  public private(set) var pages: [PageRecord] = []
  /// Whether the server has confirmed ``pages`` in this session.
  public private(set) var isSynced = false
  /// The last failure of the subscription or an action.
  public private(set) var failure: (any Error)?

  private let connection: HarmonyConnection
  private let minter: Minter

  public init(connection: HarmonyConnection, minter: Minter = .system) {
    self.connection = connection
    self.minter = minter
  }

  /// The pages directly under `parent`, or at the top for `nil`.
  public func children(of parent: String?) -> [PageRecord] {
    pages.filter { $0.parent == parent }
  }

  private let live = LiveSnapshots()

  /// Subscribes to the pages until the calling task is cancelled.
  public func run() async {
    do {
      for try await snapshot in connection.pages() {
        guard !Task.isCancelled else { return }
        let next = Self.reconciled(previous: pages, incoming: snapshot.value, synced: snapshot.isSynced)
        live.apply(next.map { LiveRow($0.page, $0.version) }, isSynced: snapshot.isSynced) {
          self.pages = next
          self.isSynced = snapshot.isSynced
        }
      }
    } catch is CancellationError {
      return
    } catch {
      failure = error
      isSynced = false
    }
  }

  /// A local snapshot during reconnect can omit pages or carry an older
  /// revision. Only a complete snapshot confirms deletion. The connection
  /// belongs to one account and is replaced on a change of identity.
  static func reconciled(previous: [PageRecord], incoming: [PageRecord], synced: Bool) -> [PageRecord] {
    guard !synced, let owner = previous.first?.owner,
          previous.allSatisfy({ $0.owner == owner }), incoming.allSatisfy({ $0.owner == owner })
    else { return incoming }
    var seen = Set<String>()
    let cached = Dictionary(previous.map { ($0.page, $0) }, uniquingKeysWith: { first, _ in first })
    var result = incoming.map { page -> PageRecord in
      seen.insert(page.page)
      guard let old = cached[page.page], old.version >= page.version else { return page }
      return old
    }
    result.append(contentsOf: previous.filter { !seen.contains($0.page) })
    return result.sorted { $0.order < $1.order }
  }

  public func dismissFailure() { failure = nil }

  /// Adds a page after its siblings and answers its id, or `nil` when it was refused.
  @discardableResult
  public func create(
    title: String, section: String? = nil, parent: String? = nil, icon: String? = nil, project: String? = nil
  ) async -> String? {
    let id = minter.id()
    let order = (children(of: parent).last?.order ?? 0) + 1
    let save = PageSave(
      page: id, parent: parent, title: title, icon: icon, section: section, order: order, project: project, at: minter.now())
    return await attempt { try await connection.savePage(save) } ? id : nil
  }

  /// Saves `page` changed by `edit`.
  public func update(_ page: PageRecord, _ edit: (inout PageSave) -> Void) async {
    var save = PageSave(
      page: page.page, parent: page.parent, title: page.title, icon: page.icon,
      section: page.section, blocks: page.blocks, order: page.order, project: page.project, at: minter.now())
    edit(&save)
    _ = await attempt { try await connection.savePage(save) }
  }

  /// Deletes `page`.
  public func delete(_ page: PageRecord) async {
    _ = await attempt { try await connection.deletePage(PageTarget(page: page.page)) }
  }

  private func attempt(_ action: () async throws -> Void) async -> Bool {
    do {
      try await action()
      return true
    } catch is CancellationError {
      return false
    } catch {
      failure = error
      return false
    }
  }
}
