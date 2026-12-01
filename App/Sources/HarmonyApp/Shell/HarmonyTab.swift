/// The bottom tab bar's tabs on touch devices: the ChatGPT/Claude-style
/// navigation. Catalyst and macOS keep the sidebar's page rows instead.
enum HarmonyTab: String, CaseIterable, Hashable {
  /// New chats and chat conversations.
  case chat
  /// The projects page.
  case projects
  /// The Work page and work conversations.
  case work
  /// The library page.
  case library

  var title: String {
    switch self {
    case .chat: "Chat"
    case .projects: "Projects"
    case .work: "Work"
    case .library: "Library"
    }
  }

  /// The tab's icon, filled while it is selected.
  func systemImage(selected: Bool) -> String {
    switch self {
    case .chat: selected ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right"
    case .projects: selected ? "folder.fill" : "folder"
    case .work: selected ? "hammer.fill" : "hammer"
    case .library: selected ? "books.vertical.fill" : "books.vertical"
    }
  }
}
