/// `harmony-search`'s answer: the matching messages, newest first.
public struct MessageSearchResults: Codable, Sendable, Equatable {
  public var hits: [MessageSearchHit]
  public init(hits: [MessageSearchHit]) { self.hits = hits }
}

/// One message that matched, with its conversation and the text around the
/// first match.
public struct MessageSearchHit: Codable, Sendable, Equatable, Identifiable {
  public var conversation: String
  public var message: String
  public var project: String?
  public var title: String
  public var kind: ConversationKind
  /// The message text around the first match, on one line.
  public var snippet: String
  public var created: Int64

  public var id: String { message }

  public init(
    conversation: String, message: String, project: String?, title: String, kind: ConversationKind,
    snippet: String, created: Int64
  ) {
    self.conversation = conversation
    self.message = message
    self.project = project
    self.title = title
    self.kind = kind
    self.snippet = snippet
    self.created = created
  }
}
