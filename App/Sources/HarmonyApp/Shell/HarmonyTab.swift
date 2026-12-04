/// The touch tab bar's permanent destinations and optional shortcut.
enum HarmonyTab: Hashable {
  case home, bot, more
  case pinned(MoreDestination)

  /// The page a fresh tab opens, or returns to when reselected.
  var root: AppRoute {
    switch self {
    case .home: .overview
    case .bot: .bot
    case .more: .more
    case .pinned(let card): card.route
    }
  }

  var title: String {
    switch self {
    case .home: "Home"
    case .bot: "Bot"
    case .more: "More"
    case .pinned(let card): card.title
    }
  }

  var systemImage: String {
    switch self {
    case .home: "house"
    case .bot: "cloud"
    case .more: "circle.grid.2x2.fill"
    case .pinned(let card): card.symbol
    }
  }
}
