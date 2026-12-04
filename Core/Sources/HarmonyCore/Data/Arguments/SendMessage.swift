/// Arguments of `harmony-send`: the user's message and the reply it asks for.
///
/// For a new conversation, `newConversation` carries what creating it needs.
/// An edit is a new message with the edited message's `parent`; a retry sends
/// no new text and names the user message to answer again in `retry`.
public struct SendMessage: Codable, Sendable, Equatable {
  /// The `reply` command's id.
  public var command: String
  public var conversation: String
  /// Set when the conversation does not exist yet.
  public var newConversation: NewConversation?
  /// The new user message's id; nil for a retry.
  public var message: String?
  /// The message the new one follows; nil for the first message.
  public var parent: String?
  public var text: String
  public var attachments: [AttachmentRecord]
  /// An earlier message in this conversation to quote. This does not select a branch.
  public var replyTo: String?
  /// Submit only if the failed turn still matches this text, quote and attachments.
  public var restoringUnsent: Bool?
  /// For a retry: the existing user message to answer again.
  public var retry: String?
  public var modelRoute: ModelRoute?
  public var thinking: String?
  public var at: Int64

  public init(
    command: String,
    conversation: String,
    newConversation: NewConversation? = nil,
    message: String?,
    parent: String?,
    text: String,
    attachments: [AttachmentRecord] = [],
    replyTo: String? = nil,
    retry: String? = nil,
    modelRoute: ModelRoute? = nil,
    thinking: String? = nil,
    at: Int64
  ) {
    self.command = command
    self.conversation = conversation
    self.newConversation = newConversation
    self.message = message
    self.parent = parent
    self.text = text
    self.attachments = attachments
    self.replyTo = replyTo
    self.retry = retry
    self.modelRoute = modelRoute
    self.thinking = thinking
    self.at = at
  }
}

/// What creating a conversation from its first message needs.
public struct NewConversation: Codable, Sendable, Equatable {
  /// The project the conversation starts in, or nil for none.
  public var project: String?
  public var title: String
  public var kind: ConversationKind
  /// The Work folder's path it works in (docs/DATA.md, Where a conversation
  /// works).
  public var folder: String?
  /// The computer it works on, a tunnel device id; nil for Cloud. Older apps
  /// send none: the computer of the owner's Work folder at `folder` is taken.
  public var device: String?
  /// True starts the conversation with experimental bash mode on
  /// (docs/BASH_MODE.md); nil or false starts it off.
  public var bashMode: Bool?
  /// Set to start the conversation as a temporary one.
  public var temporary: TemporaryChat?
  /// The Work conversation it is a sub-agent of; nil for any other
  /// (docs/DATA.md, Sub-agents).
  public var parent: String?
  /// Where it works, given ``folder``; nil takes the account's choice for a
  /// new chat, or for sub-agents (docs/DATA.md, Mounts).
  public var place: WorkPlaceChoice?

  public init(
    project: String? = nil, title: String, kind: ConversationKind = .chat, folder: String? = nil,
    device: String? = nil, bashMode: Bool? = nil, temporary: TemporaryChat? = nil, parent: String? = nil,
    place: WorkPlaceChoice? = nil
  ) {
    self.device = device
    self.parent = parent
    self.project = project
    self.title = title
    self.kind = kind
    self.folder = folder
    self.bashMode = bashMode
    self.temporary = temporary
    self.place = place
  }
}

/// Arguments of `harmony-stop`.
public struct StopReply: Codable, Sendable, Equatable {
  public var command: String
  public var conversation: String
  public var at: Int64

  public init(command: String, conversation: String, at: Int64) {
    self.command = command
    self.conversation = conversation
    self.at = at
  }
}
