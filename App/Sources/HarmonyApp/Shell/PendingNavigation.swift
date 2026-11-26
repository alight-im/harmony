/// A navigation the sidebar asked for, run once the sidebar has glided shut.
enum PendingNavigation: Hashable {
  /// Show a conversation (`project` is the one it belongs to, if any).
  case conversation(id: String, project: String?)
  /// Show the new-chat screen.
  case newConversation
  /// Show a page.
  case page(AppRoute)
}
