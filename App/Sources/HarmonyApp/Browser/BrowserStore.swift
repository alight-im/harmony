import Foundation
import HarmonyClient
import HarmonyCore
import Kten
import Logging
import Observation

/// The browser spaces, tabs and per-site engine choices of the signed-in account.
///
/// The store subscribes to one private app-data namespace and writes each
/// entity as one Kten document. That keeps phase 1 independent of the schema
/// files while they carry other in-flight work, without giving up sync: every
/// row is durable on the replica at once and replicates through the ordinary
/// KwiftDB mutation path. The records' fields are the browser tables' fields,
/// so the dedicated-table migration changes only persistence.
@MainActor
@Observable
final class BrowserStore {
  /// The spaces, sorted by their strip order.
  private(set) var spaces: [BrowserSpaceRecord] = []
  /// Every open tab, in no promised order; use ``tabs(in:)`` for drawing.
  private(set) var tabs: [BrowserTabRecord] = []
  /// Per-site engine choices by site.
  private(set) var siteEngines: [String: BrowserSiteEngineRecord] = [:]
  /// Whether the server has confirmed the browser state in this session.
  private(set) var isSynced = false
  /// The last storage failure, shown in the browser chrome.
  private(set) var failure: String?

  @ObservationIgnored private let connection: HarmonyConnection
  @ObservationIgnored private let minter: Minter
  @ObservationIgnored private let writes: AsyncStream<BrowserWrite>
  @ObservationIgnored private let writeSink: AsyncStream<BrowserWrite>.Continuation
  @ObservationIgnored private var controllers: [String: BrowserTabController] = [:]
  @ObservationIgnored private var ensuredDefaultSpace = false

  private static let logger = Logger(label: "harmony.browser")
  /// The app-data namespace. It is intentionally not a plug-in id: the shell
  /// owns these values and no App may read or write them.
  static let app = "harmony-browser"

  init(connection: HarmonyConnection, minter: Minter = .system) {
    self.connection = connection
    self.minter = minter
    (writes, writeSink) = AsyncStream.makeStream(of: BrowserWrite.self, bufferingPolicy: .unbounded)
  }

  /// Follows synced state and applies writes in order until cancelled.
  func run() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await self.observe() }
      group.addTask { await self.applyWrites() }
    }
  }

  /// The tabs of `space`, pinned first and then in their position.
  func tabs(in space: String) -> [BrowserTabRecord] {
    tabs.filter { $0.space == space }.sorted { left, right in
      if left.pinned != right.pinned { return left.pinned && !right.pinned }
      if left.position != right.position { return left.position < right.position }
      return left.tab < right.tab
    }
  }

  /// The active tab of `space`: the one most recently active, or the first.
  func activeTab(in space: String) -> BrowserTabRecord? {
    tabs(in: space).max { left, right in
      if left.lastActive != right.lastActive { return left.lastActive < right.lastActive }
      return left.position > right.position
    }
  }

  /// The web-view controller of `tab`, kept alive while the tab is open so
  /// navigation history, scroll position and page state survive tab switches.
  func controller(for tab: BrowserTabRecord) -> BrowserTabController {
    if let controller = controllers[tab.tab] { return controller }
    let controller = BrowserTabController(tab: tab.tab, initialURL: tab.url)
    controller.store = self
    controllers[tab.tab] = controller
    return controller
  }

  /// Makes the first browser space and its start tab. The ids are stable, so
  /// two devices that begin while offline converge on the same rows rather
  /// than creating duplicate homes.
  func ensureDefaultSpace() {
    guard spaces.isEmpty, !ensuredDefaultSpace else { return }
    ensuredDefaultSpace = true
    let now = minter.now()
    let space = BrowserSpaceRecord(
      space: "default", name: "Personal", order: 1, created: now, updated: now)
    let tab = BrowserTabRecord(
      tab: "default-start", space: space.space, url: BrowserInternalPage.newTab,
      title: BrowserInternalPage.title(for: BrowserInternalPage.newTab), position: 0,
      lastActive: now, created: now, updated: now)
    upsert(space)
    upsert(tab)
  }

  /// Creates a browser space at the end of the strip and answers it with its
  /// first tab already open.
  @discardableResult
  func createSpace() -> BrowserSpaceRecord {
    let now = minter.now()
    let space = BrowserSpaceRecord(
      space: minter.id(), name: nextSpaceName(), color: nextSpaceColor(), icon: .compass,
      order: (spaces.map(\.order).max() ?? 0) + 1, created: now, updated: now)
    upsert(space)
    _ = createTab(in: space.space, activate: true)
    return space
  }

  /// Saves a space's editable identity.
  func updateSpace(
    _ space: String,
    name: String? = nil,
    color: BrowserSpaceColor? = nil,
    icon: BrowserSpaceIcon? = nil
  ) {
    guard var record = spaces.first(where: { $0.space == space }) else { return }
    if let name {
      let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return }
      record.name = trimmed
    }
    if let color { record.color = color }
    if let icon { record.icon = icon }
    record.updated = minter.now()
    upsert(record)
  }

  /// Moves a space one world through the strip, including across the AI boundary.
  func moveSpace(_ space: String, direction: HorizontalDirection) {
    let reordered = BrowserStripOrdering.moving(space, in: spaces, direction: direction)
    let now = minter.now()
    for record in reordered where record.order != spaces.first(where: { $0.space == record.space })?.order {
      var record = record
      record.updated = now
      upsert(record)
    }
  }

  /// Deletes a browser space and every tab in it. The last browser space may
  /// not be deleted: the shell's model is one AI space plus one or more
  /// browser spaces.
  func deleteSpace(_ space: String) {
    guard spaces.count > 1 else { return }
    for tab in tabs(in: space) {
      tabs.removeAll { $0.tab == tab.tab }
      controllers.removeValue(forKey: tab.tab)
      writeSink.yield(.deleteTab(tab.tab))
    }
    spaces.removeAll { $0.space == space }
    writeSink.yield(.deleteSpace(space))
  }

  /// Opens a tab in `space` and answers it. New tabs start on Harmony's start page.
  @discardableResult
  func createTab(in space: String, url: String = BrowserInternalPage.newTab, activate: Bool = true) -> BrowserTabRecord {
    let now = minter.now()
    let position = (tabs(in: space).map(\.position).max() ?? -1) + 1
    let tab = BrowserTabRecord(
      tab: minter.id(), space: space, url: url, title: BrowserInternalPage.title(for: url), position: position,
      lastActive: activate ? now : 0, created: now, updated: now)
    upsert(tab)
    return tab
  }

  /// Opens Settings as a tab in `space`, or selects the one already open.
  @discardableResult
  func openSettings(in space: String) -> BrowserTabRecord {
    if let existing = tabs(in: space).first(where: { $0.url == BrowserInternalPage.settings }) {
      select(existing.tab)
      return existing
    }
    return createTab(in: space, url: BrowserInternalPage.settings, activate: true)
  }

  /// Closes `tab`, activating its nearest neighbor when it was active.
  func closeTab(_ tab: String) {
    guard let closing = tabs.first(where: { $0.tab == tab }) else { return }
    let siblings = tabs(in: closing.space)
    let wasActive = activeTab(in: closing.space)?.tab == tab
    tabs.removeAll { $0.tab == tab }
    controllers.removeValue(forKey: tab)
    writeSink.yield(.deleteTab(tab))
    guard wasActive, let index = siblings.firstIndex(where: { $0.tab == tab }) else { return }
    let remaining = siblings.filter { $0.tab != tab }
    let replacement = remaining.indices.contains(index) ? remaining[index] : remaining.last
    if let replacement { select(replacement.tab) }
  }

  /// Marks `tab` active in its space.
  func select(_ tab: String) {
    guard var record = tabs.first(where: { $0.tab == tab }) else { return }
    let now = minter.now()
    guard record.lastActive != now else { return }
    record.lastActive = now
    record.updated = now
    upsert(record)
  }

  /// Navigates `tab` to `url`, immediately updating the synced location.
  func navigate(_ tab: String, to url: URL) {
    guard var record = tabs.first(where: { $0.tab == tab }) else { return }
    record.url = url.absoluteString
    record.title = BrowserInternalPage.isInternal(record.url)
      ? BrowserInternalPage.title(for: record.url)
      : (url.host ?? url.absoluteString)
    record.updated = minter.now()
    upsert(record)
    controllers[tab]?.load(url.absoluteString)
  }

  /// A web view committed `url`; it may differ from the tab's last requested
  /// address after redirects, reloads or back/forward navigation.
  func tab(_ tab: String, didCommitURL url: String) {
    guard var record = tabs.first(where: { $0.tab == tab }), record.url != url else { return }
    record.url = url
    record.updated = minter.now()
    upsert(record)
  }

  /// A web view learned its page's title.
  func tab(_ tab: String, didReceiveTitle title: String) {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, var record = tabs.first(where: { $0.tab == tab }), record.title != trimmed else { return }
    record.title = trimmed
    record.updated = minter.now()
    upsert(record)
  }

  /// Toggles whether `tab` is pinned.
  func togglePinned(_ tab: String) {
    guard var record = tabs.first(where: { $0.tab == tab }) else { return }
    record.pinned.toggle()
    record.updated = minter.now()
    upsert(record)
  }

  /// Saves the engine choice for `site`; nil clears the override.
  func setEngine(_ engine: BrowserEngine?, forSite site: String) {
    guard !site.isEmpty else { return }
    if let engine {
      let record = BrowserSiteEngineRecord(site: site, engine: engine, updated: minter.now())
      siteEngines[site] = record
      writeSink.yield(.saveSiteEngine(record))
    } else {
      siteEngines.removeValue(forKey: site)
      writeSink.yield(.deleteSiteEngine(site))
    }
  }

  /// Clears the visible storage failure.
  func dismissFailure() { failure = nil }

  // MARK: Local application

  private func upsert(_ space: BrowserSpaceRecord) {
    spaces.removeAll { $0.space == space.space }
    spaces.append(space)
    spaces.sort { left, right in
      if left.order != right.order { return left.order < right.order }
      if left.created != right.created { return left.created < right.created }
      return left.space < right.space
    }
    writeSink.yield(.saveSpace(space))
  }

  private func upsert(_ tab: BrowserTabRecord) {
    tabs.removeAll { $0.tab == tab.tab }
    tabs.append(tab)
    writeSink.yield(.saveTab(tab))
  }

  private func observe() async {
    do {
      for try await snapshot in connection.appData(app: Self.app) {
        apply(snapshot.value)
        isSynced = snapshot.isSynced
        ensureDefaultSpace()
      }
    } catch is CancellationError {
      Self.logger.info("browser state stopped: cancelled")
    } catch {
      failure = "Browser state stopped syncing: \(error.localizedDescription)"
      Self.logger.error("browser state ended", metadata: ["error": "\(error)"])
    }
  }

  private func apply(_ rows: [AppDataRecord]) {
    var spaces: [BrowserSpaceRecord] = []
    var tabs: [BrowserTabRecord] = []
    var engines: [String: BrowserSiteEngineRecord] = [:]
    var decodeFailures: [String] = []
    let decoder = KtenDecoder()
    for row in rows {
      do {
        if let id = row.dataKey.removingPrefix(Self.spacePrefix) {
          spaces.append(try decoder.decode(BrowserSpaceRecord.self, from: row.value))
          if spaces.last?.space != id { throw BrowserStoreError.keyMismatch(row.dataKey) }
        } else if let id = row.dataKey.removingPrefix(Self.tabPrefix) {
          tabs.append(try decoder.decode(BrowserTabRecord.self, from: row.value))
          if tabs.last?.tab != id { throw BrowserStoreError.keyMismatch(row.dataKey) }
        } else if let id = row.dataKey.removingPrefix(Self.sitePrefix) {
          let record = try decoder.decode(BrowserSiteEngineRecord.self, from: row.value)
          if record.site != id { throw BrowserStoreError.keyMismatch(row.dataKey) }
          engines[record.site] = record
        }
      } catch {
        decodeFailures.append("\(row.dataKey): \(error)")
      }
    }
    self.spaces = spaces.sorted { left, right in
      if left.order != right.order { return left.order < right.order }
      if left.created != right.created { return left.created < right.created }
      return left.space < right.space
    }
    self.tabs = tabs
    siteEngines = engines
    if let first = decodeFailures.first {
      failure = "Some browser state could not be read: \(first)"
      Self.logger.error("browser state rows did not decode", metadata: ["errors": "\(decodeFailures.joined(separator: "; "))"])
    }
  }

  private func applyWrites() async {
    let encoder = KtenEncoder()
    for await write in writes {
      do {
        switch write {
        case .saveSpace(let space):
          try await connection.saveAppData(AppDataSave(
            app: Self.app, key: Self.spacePrefix + space.space, value: encoder.encode(space), at: space.updated))
        case .deleteSpace(let space):
          try await connection.deleteAppData(AppDataTarget(app: Self.app, key: Self.spacePrefix + space))
        case .saveTab(let tab):
          try await connection.saveAppData(AppDataSave(
            app: Self.app, key: Self.tabPrefix + tab.tab, value: encoder.encode(tab), at: tab.updated))
        case .deleteTab(let tab):
          try await connection.deleteAppData(AppDataTarget(app: Self.app, key: Self.tabPrefix + tab))
        case .saveSiteEngine(let record):
          try await connection.saveAppData(AppDataSave(
            app: Self.app, key: Self.sitePrefix + record.site, value: encoder.encode(record), at: record.updated))
        case .deleteSiteEngine(let site):
          try await connection.deleteAppData(AppDataTarget(app: Self.app, key: Self.sitePrefix + site))
        }
      } catch is CancellationError {
        return
      } catch {
        failure = "Browser state could not be saved: \(error.localizedDescription)"
        Self.logger.error("browser state write failed", metadata: ["error": "\(error)"])
      }
    }
  }

  private func nextSpaceName() -> String {
    let names = Set(spaces.map(\.name))
    for candidate in ["Work", "Personal", "Research", "Reading"] where !names.contains(candidate) {
      return candidate
    }
    return "Space \(spaces.count + 1)"
  }

  private func nextSpaceColor() -> BrowserSpaceColor {
    let used = Set(spaces.map(\.color))
    return BrowserSpaceColor.allCases.first { !used.contains($0) } ?? .blue
  }

  private static let spacePrefix = "space:"
  private static let tabPrefix = "tab:"
  private static let sitePrefix = "site:"
}

/// One durable browser write, applied in the order the interface produced it.
private enum BrowserWrite: Sendable {
  case saveSpace(BrowserSpaceRecord)
  case deleteSpace(String)
  case saveTab(BrowserTabRecord)
  case deleteTab(String)
  case saveSiteEngine(BrowserSiteEngineRecord)
  case deleteSiteEngine(String)
}

/// A malformed browser row in app data.
private enum BrowserStoreError: Error, Equatable {
  /// The row's key and encoded id disagree, so applying it would corrupt identity.
  case keyMismatch(String)
}

private extension String {
  /// The remainder after `prefix`, or nil when the string does not start with it.
  func removingPrefix(_ prefix: String) -> String? {
    guard hasPrefix(prefix) else { return nil }
    return String(dropFirst(prefix.count))
  }
}
