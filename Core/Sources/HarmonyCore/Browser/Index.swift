import Foundation

/// The live working set, indexed by tab identity and by its owning space or profile.
public struct BrowserIndex: Sendable {
  /// All known profiles.
  public private(set) var profiles: [String: BrowserEntry.Profile] = [:]
  /// All known spaces.
  public private(set) var spaces: [String: BrowserEntry.Space] = [:]
  /// Open tabs only.
  public private(set) var tabs: [String: BrowserEntry.Tab] = [:]
  /// User folders.
  public private(set) var folders: [String: BrowserEntry.Folder] = [:]
  /// Current inactivity limit.
  public private(set) var retention = BrowserEntry.Retention.halfDay
  private var members: [String: Set<String>] = [:]
  private var favorites: [String: Set<String>] = [:]

  /// Creates an empty library before the replica starts.
  public init() {}

  /// Spaces on either side of the single AI space.
  public var ordered: [BrowserEntry.Space] {
    spaces.values.sorted { ($0.order, $0.id) < ($1.order, $1.id) }
  }

  /// Returns only tabs visible in this space, including profile favorites.
  public func visible(in space: BrowserEntry.Space) -> [BrowserEntry.Tab] {
    let ids = (members[space.id] ?? []).union(favorites[space.profile] ?? [])
    return ids.compactMap { tabs[$0] }.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
  }

  /// Updates the secondary indexes along with the live entry.
  public mutating func insert(_ entry: BrowserEntry) {
    switch entry {
    case .space(let space): spaces[space.id] = space
    case .profile(let profile): profiles[profile.id] = profile
    case .folder(let folder): folders[folder.id] = folder
    case .retention(let policy): retention = policy
    case .tab(let tab):
      removeTab(tab.id)
      tabs[tab.id] = tab
      switch tab.placement {
      case .favorite(let profile): favorites[profile, default: []].insert(tab.id)
      case .today(let space), .pinned(let space, _): members[space, default: []].insert(tab.id)
      }
    }
  }

  /// Drops the tab from all live indexes when closed or archived.
  public mutating func removeTab(_ id: String) {
    guard let old = tabs.removeValue(forKey: id) else { return }
    switch old.placement {
    case .favorite(let profile): favorites[profile]?.remove(id)
    case .today(let space), .pinned(let space, _): members[space]?.remove(id)
    }
  }
}
