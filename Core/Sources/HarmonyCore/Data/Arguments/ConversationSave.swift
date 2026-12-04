/// Arguments of `harmony-conversation-save`.
///
/// Creates the conversation when it does not exist (then `title` is
/// required). For an existing one, every nil field is left as it is.
/// `project` moves the conversation into that project, or out of any project
/// when empty.
public struct ConversationSave: Codable, Sendable, Equatable {
  public var conversation: String
  public var project: String?
  public var title: String?
  public var kind: ConversationKind?
  /// True pins, false unpins.
  public var pinned: Bool?
  /// True archives, false restores.
  public var archived: Bool?
  public var modelRoute: ModelRoute?
  public var thinking: String?
  public var activeLeaf: String?
  public var folder: String?
  /// True turns experimental bash mode on, false turns it off; nil leaves it
  /// as it is (docs/BASH_MODE.md).
  public var bashMode: Bool?
  /// True saves a temporary conversation: it joins history and its next
  /// replies read and teach memory again.
  public var keep: Bool?
  public var at: Int64

  public init(
    conversation: String,
    project: String? = nil,
    title: String? = nil,
    kind: ConversationKind? = nil,
    pinned: Bool? = nil,
    archived: Bool? = nil,
    modelRoute: ModelRoute? = nil,
    thinking: String? = nil,
    activeLeaf: String? = nil,
    folder: String? = nil,
    bashMode: Bool? = nil,
    keep: Bool? = nil,
    at: Int64
  ) {
    self.conversation = conversation
    self.project = project
    self.title = title
    self.kind = kind
    self.pinned = pinned
    self.archived = archived
    self.modelRoute = modelRoute
    self.thinking = thinking
    self.activeLeaf = activeLeaf
    self.folder = folder
    self.bashMode = bashMode
    self.keep = keep
    self.at = at
  }

  /// Whether this changes the model or thinking level and nothing else.
  var changesOnlyModel: Bool {
    self == ConversationSave(conversation: conversation, modelRoute: modelRoute, thinking: thinking, at: at)
  }
}

/// Arguments of `harmony-conversation-delete` and `harmony-conversation-read`.
public struct ConversationTarget: Codable, Sendable, Equatable {
  public var conversation: String
  public var at: Int64
  public init(conversation: String, at: Int64) {
    self.conversation = conversation
    self.at = at
  }
}
