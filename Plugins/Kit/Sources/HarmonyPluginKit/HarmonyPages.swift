import Foundation
import HarmonyPluginWire

/// The account's pages (docs/PAGES.md), for apps that read and edit them.
///
/// Call ``watch()`` once, say from `onAppear`; the host then sends the pages
/// now and on every change, and views that read ``all`` resolve again. Saves
/// and deletes show at once and go to the server through the host.
@MainActor
public enum HarmonyPages {
  /// The pages, ascending by `order`.
  public private(set) static var all: [PluginPage] = []
  /// Whether the host has sent the pages at least once.
  public private(set) static var isLoaded = false

  public static func watch() { HarmonyOutbox.post(.watchPages) }

  /// The pages directly under `parent`, or at the top for nil, in order.
  public static func children(of parent: String?) -> [PluginPage] {
    all.filter { $0.parent == parent }.sorted(by: pageOrder)
  }

  public static func page(_ id: String) -> PluginPage? { all.first { $0.id == id } }

  /// Adds a page after its siblings and returns it.
  @discardableResult
  public static func create(title: String, parent: String? = nil) -> PluginPage {
    let order = (children(of: parent).map(\.order).max() ?? 0) + 1
    let page = PluginPage(id: UUID().uuidString.lowercased(), parent: parent, title: title, order: order)
    save(page)
    return page
  }

  public static func save(_ page: PluginPage) {
    if let index = all.firstIndex(where: { $0.id == page.id }) { all[index] = page } else { all.append(page) }
    all.sort { $0.order < $1.order }
    HarmonyOutbox.post(.savePage(page))
  }

  /// Deletes one page; the pages inside it move to the top (PAGES.md,
  /// Operations).
  public static func delete(_ id: String) {
    all.removeAll { $0.id == id }
    HarmonyOutbox.post(.deletePage(id: id))
  }

  static func receive(_ pages: [PluginPage]) {
    all = pages.sorted { $0.order < $1.order }
    isLoaded = true
  }
}

/// Siblings by `order`, then by title.
private func pageOrder(_ left: PluginPage, _ right: PluginPage) -> Bool {
  left.order == right.order ? left.title.localizedStandardCompare(right.title) == .orderedAscending : left.order < right.order
}
