import HarmonyCore

/// When a conversation's title is generated (docs/DATA.md, Titles): after
/// the replies to its first and second messages, then, outside Work, once
/// the person has stopped writing for ``idle``, from the fifth message on.
enum ConversationTitleSchedule {
  /// When the titler runs after a reply.
  enum Timing: Sendable, Equatable {
    /// As soon as the reply completes.
    case now
    /// Once nothing new has been sent for ``ConversationTitleSchedule/idle``.
    case afterIdle
  }

  /// How long the person must have stopped writing before a later title.
  static let idle: Duration = .seconds(120)
  /// The fewest user messages a conversation needs before titles follow
  /// pauses.
  static let idleMinimumMessages = 5

  /// When to title a conversation of `kind` whose branch now holds
  /// `userMessages` user messages; nil leaves its title as it is.
  static func timing(userMessages: Int, kind: ConversationKind) -> Timing? {
    switch userMessages {
    case 1, 2: .now
    case idleMinimumMessages...: kind == .work ? nil : .afterIdle
    default: nil
    }
  }

  /// Whether the titler may still replace `conversation`'s title: it is the
  /// last one generated, so the person has not renamed it. A conversation
  /// never titled under this rule (``ConversationRecord/generatedTitle`` nil)
  /// takes only its first two titles, so a rename made before it can never
  /// be overwritten later. A code review session keeps the title its review
  /// gave it (docs/REVIEW.md, Review sessions).
  static func mayRetitle(_ conversation: ConversationRecord, userMessages: Int) -> Bool {
    guard !conversation.isReviewSession else { return false }
    guard let generated = conversation.generatedTitle else { return userMessages <= 2 }
    return generated == conversation.title
  }
}
