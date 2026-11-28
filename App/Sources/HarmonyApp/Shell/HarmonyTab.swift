/// The bottom tab bar's tabs on touch devices: the ChatGPT/Claude-style
/// navigation. Catalyst and macOS keep the sidebar's page rows instead.
enum HarmonyTab: String, CaseIterable, Hashable {
  /// New chats and chat conversations.
  case chat
  /// The projects page.
  case projects
  /// The Work page and work conversations.
  case work
  /// The Apps page: plugins and skills.
  case apps
  /// The library page.
  case library

  var title: String {
    switch self {
    case .chat: "Chat"
    case .projects: "Projects"
    case .work: "Work"
    case .apps: "Apps"
    case .library: "Library"
    }
  }

  /// The tab's icon: always the outline symbol, selected or not, so the
  /// bar never fills it.
  func systemImage(selected: Bool) -> String {
    switch self {
    case .chat: "bubble.left.and.bubble.right"
    case .projects: "folder"
    case .work: "hammer"
    case .apps: "square.grid.2x2"
    case .library: "books.vertical"
    }
  }
}
