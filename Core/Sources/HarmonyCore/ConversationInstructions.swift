import Foundation

/// How the person wants Harmony to talk with them, as the
/// `agent.conversation-instructions` prompt section gives it: what they wrote
/// themselves and what the librarian learned from their conversations. Both
/// show, and can be edited, under Personalization in the app
/// (docs/DATA.md, Conversation instructions).
///
/// Unlike memory, which is background, every reply follows them.
public struct ConversationInstructions: Sendable, Equatable {
  /// The most characters the librarian's part may have: every reply reads it.
  public static let limit = 4_000

  /// What the person wrote: `preferences.profile`.
  public let written: String
  /// What the librarian keeps: `memory_documents.conversationInstructions`.
  public let learned: String

  /// Takes both texts without the blank space around them; nil is empty.
  public init(written: String?, learned: String?) {
    self.written = written?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.learned = learned?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  }

  /// Whether there is nothing to follow, so the prompt leaves the section out.
  public var isEmpty: Bool { written.isEmpty && learned.isEmpty }

  /// The section's values, with a word for the part that is empty.
  var promptValues: [String: String] {
    ["written": written.isEmpty ? "(nothing)" : written, "learned": learned.isEmpty ? "(nothing yet)" : learned]
  }
}
