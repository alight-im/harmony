import Foundation

/// What is typed but not sent, per conversation, kept on the device so
/// leaving a chat and coming back never loses it.
enum ComposerDrafts {
  private static func key(_ conversation: String) -> String { "composer.draft.\(conversation)" }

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
