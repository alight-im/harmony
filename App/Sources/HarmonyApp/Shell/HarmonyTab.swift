/// Harmony's primary destinations in the touch tab bar and sidebar.
enum HarmonyTab: String, CaseIterable, Hashable {
  case chat
  case projects
  case work
  case apps
  case library

  /// The page a fresh tab opens, or returns to when reselected.
  var root: AppRoute {
    switch self {
    case .chat: .home
    case .projects: .projects
    case .work: .work
    case .apps: .apps
    case .library: .library
    }
  }

  /// The destination's visible and spoken name.
  var title: String {
    switch self {
    case .chat: "Chat"
    case .projects: "Projects"
    case .work: "Work"
    case .apps: "Apps"
    case .library: "Library"
    }
  }

  /// The SF Symbol used in both places that show the destination.
  var systemImage: String {
    switch self {
    case .chat: "bubble.left.and.bubble.right"
    case .projects: "folder"
    case .work: "hammer"
    case .apps: "square.grid.2x2"
    case .library: "books.vertical"
    }
  }
}
