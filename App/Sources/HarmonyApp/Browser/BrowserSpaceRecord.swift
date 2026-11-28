/// One synced browser space: a context in the shell's horizontal strip.
///
/// Phase 1 encodes one of these as a Kten document in the browser's app-data
/// namespace. The field names are the dedicated `spaces` table's field names,
/// so the store's migration is a change of storage, not of meaning.
struct BrowserSpaceRecord: Codable, Sendable, Equatable, Identifiable {
  /// The space id, a lowercase UUID the app made (`default` only for the
  /// convergent first space made before sign-in state can sync).
  var space: String
  var name: String
  var color: BrowserSpaceColor
  var icon: BrowserSpaceIcon
  /// Position relative to the AI space: negative before it, positive after it.
  var order: Int
  /// The engine tabs in the space use unless their site overrides it.
  var defaultEngine: BrowserEngine
  var created: Int64
  var updated: Int64

  var id: String { space }

  init(
    space: String,
    name: String,
    color: BrowserSpaceColor = .blue,
    icon: BrowserSpaceIcon = .compass,
    order: Int,
    defaultEngine: BrowserEngine = .webKit,
    created: Int64,
    updated: Int64
  ) {
    self.space = space
    self.name = name
    self.color = color
    self.icon = icon
    self.order = order
    self.defaultEngine = defaultEngine
    self.created = created
    self.updated = updated
  }
}
