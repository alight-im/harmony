import HarmonyCore

/// Conversations split the way the list shows them.
public struct ConversationSections: Sendable, Equatable {
  /// Pinned, not archived: most recently pinned first.
  public var pinned: [ConversationRecord]
  /// Neither pinned nor archived: most recently updated first.
  public var recent: [ConversationRecord]
  /// Archived: most recently updated first.
  public var archived: [ConversationRecord]

  /// Splits `conversations`, which the query returns most recently updated first.
  public init(_ conversations: [ConversationRecord]) {
    archived = conversations.filter { $0.archived != nil }
    let active = conversations.filter { $0.archived == nil }
    pinned = active.filter { $0.pinned != nil }.sorted {
      if $0.pinned == $1.pinned { return $0.conversation < $1.conversation }
      return ($0.pinned ?? 0) > ($1.pinned ?? 0)
    }
    recent = active.filter { $0.pinned == nil }
  }

  /// Conversations with a reply the user has not seen, archived ones excluded.
  public var unread: [ConversationRecord] { (pinned + recent).filter(\.unread) }
}
