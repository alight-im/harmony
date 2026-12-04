import Foundation

/// What is typed but not sent, kept on the device so leaving a composer and
/// coming back never loses it. Each owner has separate drafts, including
/// the new-chat screen where there is no conversation id yet.
struct ComposerDrafts {
  let owner: String
  var defaults: UserDefaults = .standard

  private func key(_ conversation: String) -> String {
    "composer.draft.owner.\(owner.utf8.count).\(owner).\(conversation)"
  }

  /// The draft of `conversation`, or an empty string.
  func text(for conversation: String) -> String {
    defaults.string(forKey: key(conversation)) ?? ""
  }

  /// Keeps `text` as the draft of `conversation`; an empty text removes it.
  func save(_ text: String, for conversation: String) {
    if text.isEmpty {
      defaults.removeObject(forKey: key(conversation))
    } else {
      defaults.set(text, forKey: key(conversation))
    }
  }
}
