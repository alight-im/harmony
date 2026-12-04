import Foundation
import HarmonyClient
import HarmonyCore
import Logging
import Observation

/// Owns the live browser for one signed-in account. Selection and renderers are local.
@MainActor
@Observable
final class BrowserStore {
  typealias Space = BrowserEntry.Space
  typealias Tab = BrowserEntry.Tab
  private(set) var library = BrowserIndex()
  var selection: BrowserStripItem? {
    didSet {
      if case .space(let id) = selection {
        UserDefaults.standard.set(id, forKey: lastSpaceKey)
      }
    }
  }
  let window = UUID().uuidString.lowercased()
  var failure: String?
  var fullAccess = false
  var request: BrowserRequest?
  var personalSignIn: SignInPage?
  private var chosen: [String: String] = [:]
  let connection: HarmonyConnection
  let minter: Minter
  let account: String
  private var lastSpaceKey: String { "browser.lastSpace." + account }
  @ObservationIgnored private var controllers: [String: any PageRenderer] = [:]
  @ObservationIgnored private var confirmed: [String: AppDataRecord] = [:]
  @ObservationIgnored private var pending: [String: [Edit]] = [:]
  @ObservationIgnored private let queue = AsyncStream.makeStream(of: Edit.self)
  private static let log = Logger(label: "harmony.browser")

  private struct Edit: Sendable {
    let token = UUID()
    let entry: BrowserEntry
    let change: BrowserChange
    let closes: Bool
  }

  init(connection: HarmonyConnection, minter: Minter, account: String) {
    self.connection = connection
    self.minter = minter
    self.account = account
  }

  var space: Space? {
    if case .space(let id) = selection { return library.spaces[id] }
    return nil
  }

  func current(_ space: Space) -> Tab? {
    if let id = chosen[space.id], let tab = library.tabs[id], tab.placement.belongs(to: space) { return tab }
    return library.visible(in: space).last
  }

  private(set) var movingForward = true

  func switchSpace(_ target: BrowserStripItem, step: Int? = nil) {
    if let step { movingForward = step > 0 }
    else if let selection {
      let items = BrowserStripItem.items(library)
      if let old = items.firstIndex(of: selection), let next = items.firstIndex(of: target) {
        movingForward = next > old
      }
    }
    selection = target
    touch()
  }

  func cycle(_ step: Int) {
    let items = BrowserStripItem.items(library)
    guard let selection, let index = items.firstIndex(of: selection) else { return }
    switchSpace(items[(index + step + items.count) % items.count], step: step)
  }

  /// Tracks foreground use independently from which tab another device is viewing.
  func touch() {
    guard let space, var tab = current(space) else { return }
    let now = minter.now()
    guard now > tab.active else { return }
    tab.active = now
    save(.tab(tab))
  }

  func select(_ tab: Tab, in space: Space) {
    guard tab.placement.belongs(to: space) else { return }
    chosen[space.id] = tab.id
    selection = .space(space.id)
    touch()
  }

  @discardableResult
  func open(_ url: String = BrowserAddress.start, in space: Space) -> String {
    if BrowserAddress.internalPage(url), url != BrowserAddress.start,
       let tab = library.visible(in: space).first(where: { $0.url == url }) {
      select(tab, in: space)
      return tab.id
    }
    let tab = Tab(id: minter.id(), placement: .today(space: space.id), url: url,
      title: BrowserAddress.title(url), at: minter.now())
    save(.tab(tab))
    chosen[space.id] = tab.id
    selection = .space(space.id)
    return tab.id
  }

  func newSpace(name: String, profile: String, icon: String) {
    let space = Space(id: minter.id(), profile: profile, name: name,
      order: max(0, library.ordered.last?.order ?? 0) + 1, icon: icon)
    save(.space(space))
    open(in: space)
  }

  func navigate(_ id: String, to input: String) {
    guard var tab = library.tabs[id] else { return }
    guard let url = BrowserAddress.resolve(input) else {
      failure = "Enter a web address or a search."
      return
    }
    tab.url = url
    tab.title = BrowserAddress.title(url)
    tab.active = minter.now()
    save(.tab(tab))
    if BrowserAddress.internalPage(url) { discard(id) }
    else { controllers[id]?.load(url) }
  }

  func tab(_ id: String, didCommitURL url: String) {
    guard var tab = library.tabs[id], tab.url != url, BrowserAddress.permits(url),
      !BrowserAddress.internalPage(url) else { return }
    tab.url = url
    tab.title = BrowserAddress.title(url)
    tab.active = minter.now()
    save(.tab(tab))
  }

  func tab(_ id: String, didReceiveTitle title: String) {
    guard var tab = library.tabs[id], !title.isEmpty, title != tab.title else { return }
    tab.title = String(title.prefix(512))
    save(.tab(tab))
  }

  func controller(_ tab: Tab, in space: Space) -> any PageRenderer {
    if let cached = controllers[tab.id], cached.profile == space.profile { return cached }
    discard(tab.id)
    let controller = SessionStore.renderer(for: tab, profile: space.profile, owner: self)
    controllers[tab.id] = controller
    return controller
  }

  private func discard(_ id: String) {
    guard let controller = controllers.removeValue(forKey: id) else { return }
    controller.detach()
  }

  private func invalidateMismatchedPages() {
    for (id, renderer) in controllers {
      guard let tab = library.tabs[id], !BrowserAddress.internalPage(tab.url) else {
        discard(id)
        continue
      }
      let expected: String?
      switch tab.placement {
      case .favorite(let profile): expected = profile
      case .pinned(let space, _), .today(let space): expected = library.spaces[space]?.profile
      }
      if expected != renderer.profile { discard(id) }
    }
  }

  func save(_ entry: BrowserEntry) {
    do {
      let now = minter.now()
      let value = try entry.save(at: now).value
      let previous: Data?
      if let last = pending[entry.id]?.last, case .put(let bytes, _, _) = last.change { previous = bytes }
      else { previous = confirmed[entry.id]?.value }
      guard value != previous else { return }
      enqueue(Edit(entry: entry, change: .put(value: value, previous: previous, at: now), closes: false))
    } catch { report(error) }
  }

  func close(_ tab: Tab, automatic: Bool = false) {
    do {
      let entry = BrowserEntry.tab(tab)
      let now = minter.now()
      let bytes = try entry.save(at: now).value
      enqueue(Edit(entry: entry,
        change: .archive(id: tab.id, previous: bytes, automatic: automatic, at: now), closes: true))
    } catch { report(error) }
  }

  private func enqueue(_ edit: Edit) {
    pending[edit.entry.id, default: []].append(edit)
    apply(edit)
    if case .space = edit.entry { invalidateMismatchedPages() }
    queue.continuation.yield(edit)
  }

  private func apply(_ edit: Edit) {
    if edit.closes, case .tab(let tab) = edit.entry {
      library.removeTab(tab.id)
      discard(tab.id)
    } else { library.insert(edit.entry) }
  }

  func run() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await self.watch() }
      group.addTask { await self.write() }
    }
  }

  private func watch() async {
    do {
      for try await snapshot in connection.appData(app: BrowserEntry.live) {
        var index = BrowserIndex()
        var records: [String: AppDataRecord] = [:]
        for row in snapshot.value {
          do {
            let item = try BrowserEntry(row: row)
            records[item.id] = row
            index.insert(item)
          } catch { report(error) }
        }
        confirmed = records
        library = index
        for edits in pending.values {
          if let edit = edits.last { apply(edit) }
        }
        invalidateMismatchedPages()
        if library.spaces.isEmpty, snapshot.isSynced {
          let profile = library.profiles["personal"] ?? BrowserEntry.Profile(id: "personal", name: "Personal")
          if library.profiles[profile.id] == nil { save(.profile(profile)) }
          save(.space(Space(id: "home", profile: profile.id, name: "Personal", order: 1)))
        }
        if selection != .ai, space == nil, let first = library.ordered.first {
          let saved = UserDefaults.standard.string(forKey: lastSpaceKey)
          let id = saved.flatMap { library.spaces[$0]?.id } ?? first.id
          selection = selection == nil && UserDefaults.standard.bool(forKey: "browser.openAI") ? .ai : .space(id)
        }
      }
    } catch { report(error) }
  }

  private func write() async {
    for await edit in queue.stream {
      let key = edit.entry.id
      do {
        let changed = try await connection.changeBrowser(edit.change)
        if changed {
          if edit.closes { confirmed.removeValue(forKey: key) }
          else if case .put(let bytes, _, let at) = edit.change {
            confirmed[key] = AppDataRecord(owner: account, app: BrowserEntry.live, key: key, value: bytes, updated: at)
          }
        }
      } catch { report(error) }
      pending[key]?.removeAll { $0.token == edit.token }
      if pending[key]?.isEmpty == true {
        pending.removeValue(forKey: key)
        do {
          if let row = confirmed[key] { library.insert(try BrowserEntry(row: row)) }
          else if case .tab(let tab) = edit.entry { library.removeTab(tab.id); discard(tab.id) }
        } catch { report(error) }
      }
    }
  }

  func archiveInactive() {
    guard library.retention != .never else { return }
    let now = minter.now()
    let foreground = space.flatMap { current($0)?.id }
    for tab in library.tabs.values where tab.id != foreground {
      if let expiry = tab.expires(library.retention), expiry <= now { close(tab, automatic: true) }
    }
  }

  func report(_ error: any Error) {
    Self.log.error("Browser operation ended", metadata: ["error": "\(error)"])
    if !(error is CancellationError) { failure = "Browser operation failed. \(explain(error))" }
  }
}
