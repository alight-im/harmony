import HarmonyCore

/// A navigation the sidebar asked for, run once the sidebar has glided shut.
enum PendingNavigation: Hashable {
  /// Show a conversation (`project` is the one it belongs to, if any). Its
  /// `kind`, when the caller knows it, picks the tab it shows in.
  case conversation(id: String, project: String?, kind: ConversationKind? = nil)
  /// Show the new-chat screen.
  case newConversation
  /// Select a primary destination, preserving its last place.
  case tab(HarmonyTab)
  /// Show a page.
  case page(AppRoute)
}
