import Foundation

import HarmonyCore

/// What is typed but not sent, kept on the device so leaving a composer and
/// coming back never loses it: per conversation, and for the new-chat screen
/// per kind and project, since every visit there starts a fresh id.
enum ComposerDrafts {
  private static func key(_ conversation: String) -> String { "composer.draft.\(conversation)" }

  /// The key of the draft on the new-chat screen for `kind` in `project`.
  static func newConversationKey(kind: ConversationKind, project: String?) -> String {
    "new.\(kind.rawValue).\(project ?? "none")"
  }

  /// The draft of `conversation`, or an empty string.
  static func text(for conversation: String) -> String {
    UserDefaults.standard.string(forKey: key(conversation)) ?? ""
  }

  /// Keeps `text` as the draft of `conversation`; an empty text removes it.
  static func save(_ text: String, for conversation: String) {
    if text.isEmpty {
      UserDefaults.standard.removeObject(forKey: key(conversation))
    } else {
      UserDefaults.standard.set(text, forKey: key(conversation))
    }
  }
}
