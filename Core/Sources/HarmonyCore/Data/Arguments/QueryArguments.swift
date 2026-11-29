/// Arguments of `harmony-project-items`.
public struct ProjectItemsQuery: Codable, Sendable, Equatable {
  public var project: String
  public init(project: String) { self.project = project }
}

/// The answer of `harmony-project-items`: what names the project.
public struct ProjectItems: Codable, Sendable, Equatable {
  /// Most recently updated first.
  public var conversations: [ConversationRecord]
  /// Most recently updated first.
  public var artifacts: [ArtifactRecord]
  /// Ascending by `order`.
  public var pages: [PageRecord]

  public init(conversations: [ConversationRecord] = [], artifacts: [ArtifactRecord] = [], pages: [PageRecord] = []) {
    self.conversations = conversations
    self.artifacts = artifacts
    self.pages = pages
  }
}

/// Arguments of `harmony-messages`.
public struct MessagesQuery: Codable, Sendable, Equatable {
  public var conversation: String
  /// Only the newest this many messages, oldest first: the page a chat
  /// list keeps ready for each chat it shows. Nil for every message.
  public var latest: Int?
  public init(conversation: String, latest: Int? = nil) {
    self.conversation = conversation
    self.latest = latest
  }
}

/// Arguments of `harmony-command`.
public struct CommandQuery: Codable, Sendable, Equatable {
  public var command: String
  public init(command: String) { self.command = command }
}

/// Arguments of `harmony-conversation`.
public struct ConversationQuery: Codable, Sendable, Equatable {
  public var conversation: String
  public init(conversation: String) { self.conversation = conversation }
}

/// Keyset pagination: nil requests the newest page. The cursor is the final
/// ordered index key from the preceding page, not an offset.
public struct ConversationPageQuery: Codable, Sendable, Equatable {
  public var after: String?
  public init(after: String? = nil) { self.after = after }
}

/// One page of navigation metadata and the cursor for the next page.
public struct ConversationPage: Codable, Sendable, Equatable {
  public var conversations: [ConversationRecord]
  public var next: String?

  public init(conversations: [ConversationRecord], next: String?) {
    self.conversations = conversations
    self.next = next
  }
}
