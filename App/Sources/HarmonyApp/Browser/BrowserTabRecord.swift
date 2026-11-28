/// One synced browser tab.
///
/// Like ``BrowserSpaceRecord``, phase 1 keeps this as one Kten document per
/// tab in app data while using the field names of the dedicated `tabs` table.
struct BrowserTabRecord: Codable, Sendable, Equatable, Identifiable {
  /// The tab id, a lowercase UUID the app made.
  var tab: String
  /// The id of the space the tab belongs to.
  var space: String
  /// The page address. Harmony's internal pages use `harmony://`.
  var url: String
  /// The title the page last reported, or the title of an internal page.
  var title: String
  /// Position among the space's tabs, ascending.
  var position: Int
  /// Whether the tab is pinned.
  var pinned: Bool
  /// This site's engine override; nil inherits the space's default.
  var engine: BrowserEngine?
  /// When the tab was last active in its space; the greatest one is active.
  var lastActive: Int64
  var created: Int64
  var updated: Int64

  var id: String { tab }

  init(
    tab: String,
    space: String,
    url: String,
    title: String,
    position: Int,
    pinned: Bool = false,
    engine: BrowserEngine? = nil,
    lastActive: Int64,
    created: Int64,
    updated: Int64
  ) {
    self.tab = tab
    self.space = space
    self.url = url
    self.title = title
    self.position = position
    self.pinned = pinned
    self.engine = engine
    self.lastActive = lastActive
    self.created = created
    self.updated = updated
  }
}

/// A site's engine choice, written by hopping engines and cleared by hopping back.
struct BrowserSiteEngineRecord: Codable, Sendable, Equatable, Identifiable {
  /// The registrable site or host the choice belongs to.
  var site: String
  var engine: BrowserEngine
  var updated: Int64

  var id: String { site }

  init(site: String, engine: BrowserEngine, updated: Int64) {
    self.site = site
    self.engine = engine
    self.updated = updated
  }
}
