import Foundation
import HarmonyHSR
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

  /// The pages directly under `parent`, or at the top for nil.
  public static func children(of parent: String?) -> [PluginPage] {
    let pages = all.map(HSRPage.init)
    do {
      let sorted = try HarmonyHelper.call(
        "pages.children", request: HSRPageChildrenRequest(pages: pages, parent: parent), as: [HSRPage].self)
      return sorted.map(PluginPage.init)
    } catch {
      HarmonyPlugin.log("The helper could not list the pages (\(error)); listing them without it.")
      return all.filter { $0.parent == parent }
    }
  }

  public static func page(_ id: String) -> PluginPage? { all.first { $0.id == id } }

  /// Adds a page after its siblings and returns it.
  @discardableResult
  public static func create(title: String, parent: String? = nil) -> PluginPage {
    let request = HSRPageCreateRequest(pages: all.map(HSRPage.init), title: title, parent: parent)
    let page: PluginPage
    do {
      page = PluginPage(try HarmonyHelper.call("pages.create", request: request, as: HSRPage.self))
    } catch {
      HarmonyPlugin.log("The helper could not create the page (\(error)); creating it without it.")
      let order = (children(of: parent).map(\.order).max() ?? 0) + 1
      page = PluginPage(id: UUID().uuidString.lowercased(), parent: parent, title: title, order: order)
    }
    save(page)
    return page
  }

  public static func save(_ page: PluginPage) {
    if let index = all.firstIndex(where: { $0.id == page.id }) { all[index] = page } else { all.append(page) }
    all.sort { $0.order < $1.order }
    HarmonyOutbox.post(.savePage(page))
  }

  public static func delete(_ id: String) {
    let request = HSRPageDeleteRequest(pages: all.map(HSRPage.init), id: id)
    let deleted: [String]
    do {
      deleted = try HarmonyHelper.call("pages.descendants", request: request, as: [String].self)
    } catch {
      HarmonyPlugin.log("The helper could not find the pages under \"\(id)\" (\(error)); deleting only that page.")
      deleted = [id]
    }
    let deletedSet = Set(deleted)
    all.removeAll { deletedSet.contains($0.id) }
    for page in deleted { HarmonyOutbox.post(.deletePage(id: page)) }
  }

  static func receive(_ pages: [PluginPage]) {
    all = pages.sorted { $0.order < $1.order }
    isLoaded = true
  }
}

private extension HSRPage {
  init(_ page: PluginPage) {
    self.init(
      id: page.id, parent: page.parent, title: page.title, icon: page.icon,
      order: page.order, created: 0, updated: 0)
  }
}

private extension PluginPage {
  /// The page the Helper answered, with the blocks ``HarmonyPages`` holds for
  /// it (the Helper works on pages without their blocks).
  @MainActor
  init(_ page: HSRPage) {
    let blocks = HarmonyPages.page(page.id)?.blocks ?? []
    self.init(id: page.id, parent: page.parent, title: page.title, icon: page.icon, blocks: blocks, order: page.order)
  }
}
