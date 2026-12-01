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

  /// Subscribes to the pages until the calling task is cancelled.
  public func run() async {
    do {
      for try await snapshot in connection.pages() {
        pages = snapshot.value
        isSynced = snapshot.isSynced
      }
    } catch {
      failure = error
    }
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
