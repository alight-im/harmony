import HarmonyCore

/// Something the sidebar shows over the whole window: Settings, search, or
/// what a conversation's menu asks first (rename, move, delete).
///
/// The sidebar does not present these itself. On a phone it lives in a
/// hosting controller of its own (``KeyboardFreeHost``), and UIKit gives a
/// presentation made from there that controller's region only: the sheet's
/// dimming and the receding page behind it stopped at the sidebar's edge.
/// The shell presents them from its root instead (``ShellPresentationHost``),
/// so they cover the window the way the system's own presentations do.
enum ShellPresentation: Equatable {
  /// Settings, as a sheet.
  case settings
  /// Search over every conversation, full screen on a phone.
  case search
  /// A conversation action that asks something first.
  case conversation(ConversationRecord, ConversationPrompt)
}
