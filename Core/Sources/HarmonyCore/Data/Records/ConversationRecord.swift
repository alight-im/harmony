/// The kind of conversation, which picks its prompts and tools.
public enum ConversationKind: String, Codable, Sendable {
  case chat
  case work
  case planning
  case review
}

/// Whether the assistant is working on a conversation.
public enum RunState: String, Codable, Sendable {
  /// Nothing is queued or running.
  case idle
  /// A reply is queued for the worker.
  case queued
  /// The worker is producing a reply.
  case running
}

/// One row of the `conversations` table.
public struct ConversationRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// The conversation id, a lowercase UUID the app made.
  public var conversation: String
  /// The project the conversation belongs to, or nil.
  public var project: String?
  public var title: String
  public var kind: ConversationKind
  /// When the conversation was pinned, or nil.
  public var pinned: Int64?
  /// When the conversation was archived, or nil.
  public var archived: Int64?
  public var runState: RunState
  /// True while a reply the user has not opened is waiting.
  public var unread: Bool
  /// When the last assistant reply finished.
  public var lastReply: Int64?
  public var modelRoute: ModelRoute?
  /// The reasoning effort, such as `high`, or nil for the model's default.
  public var thinking: String?
  /// The last message of the branch being shown.
  public var activeLeaf: String?
  /// The Work folder's path the conversation works in, picked with its
  /// computer when it was made; nil when that computer had no Work folder
  /// (docs/DATA.md, Where a conversation works).
  public var folder: String?
  /// The computer the conversation works on: a tunnel device id, or nil for
  /// Cloud (docs/DATA.md, Where a conversation works).
  public var device: String?
  /// Its own mount of the folder picked for it, wanted or made; nil when it
  /// works in the folder itself (docs/DATA.md, Mounts).
  public var mount: ConversationMount? = nil
  /// Whether experimental bash mode is on (docs/BASH_MODE.md); nil when off.
  public var bashMode: Bool?
  /// Why the last reply failed, shown in the composer on every device until
  /// it is dismissed or the next message is sent; nil when it did not fail.
  public var failure: String?
  /// The message that reply answered, taken out of the conversation: every
  /// device puts it back in the composer. Nil when nothing failed, and when
  /// the failed reply was a retry of a message that stays.
  public var unsent: UnsentMessage?
  /// Set with `failure` when a provider's safeguards stopped the reply.
  public var safeguardStop: SafeguardStop? = nil
  /// Set while the conversation is temporary: it is left out of history
  /// and its replies teach memory nothing. Nil once saved, and for every
  /// ordinary conversation.
  public var temporary: TemporaryChat?
  public var created: Int64
  public var updated: Int64
  /// The login each provider served the conversation with (Model logins).
  public var logins: [ConversationLogin]?
  /// The title the worker last generated. When `title` differs, the person
  /// renamed the conversation and titles are no longer generated (Titles).
  public var generatedTitle: String?
  /// The HSR functions a Work script loaded with `HSR.loadTools`, as called;
  /// nil before any (PLUGIN_ARCHITECTURE.md, Tool discovery).
  public var loadedTools: [String]?
  /// The tokens the last model request's context held, as the provider
  /// counted them; nil before any (docs/DATA.md, Context).
  public var contextTokens: Int64?
  /// The model's context window, in tokens.
  public var contextLimit: Int64?
  /// The history compaction target, separate from the model's context window.
  public var compactionTarget: Int64?
  /// The conversation whose sub-agent this is; nil for every other
  /// (docs/DATA.md, Sub-agents).
  public var parent: String?

  /// Whether it is in the person's lists (sidebar, Chat, Work, projects,
  /// search): not a temporary chat, and not a sub-agent, which shows only
  /// inside its parent's Tasks (docs/DATA.md, Sub-agents).
  public var isListed: Bool { temporary == nil && parent == nil && botID == nil && linkedApp == nil }

  /// The Bot whose timeline owns this private conversation, if any.
  public var botID: String? { BotRecord.id(forConversation: conversation) }
  /// Messages waiting for a working reply's next step, oldest first; nil
  /// when none (docs/DATA.md, Sub-agents, Steering).
  public var steering: [String]?
  /// Events waiting for the reply's next step, oldest first: messages sent
  /// into a running reply, sub-agent reports, monitor output and endings,
  /// workspace sync results; nil when none (docs/DATA.md, Conversation
  /// events). `steering` is what older servers wrote, still taken.
  public var events: [ConversationEvent]?
  /// How this chat became Work; nil for every conversation that did not
  /// (docs/DATA.md, Where a conversation works).
  public var upgrade: WorkUpgrade?
  /// The code review this conversation is a session of; nil for every other
  /// (docs/REVIEW.md, Review sessions).
  public var review: String?
  /// The linked app whose work this conversation does, such as `cairn` for
  /// a review Cairn asked for; nil for every other. Such a conversation is
  /// found with the app's work, not in the person's lists
  /// (docs/LINKED_APPS.md, Code review).
  public var linkedApp: String? = nil
  /// When the conversation's messages have been archived out of KwiftDB into
  /// an immutable cold blob (ACS Storage Vault / FileStore); nil while hot.
  public var coldBlob: ColdBlobRef?

  public var id: String { conversation }

  /// Whether this conversation's messages currently live in cold blob storage
  /// rather than KwiftDB.
  public var isCold: Bool { coldBlob != nil }

  /// Whether the conversation is a code review's session, which Work lists
  /// only when asked to (docs/REVIEW.md, Review sessions).
  public var isReviewSession: Bool { review != nil }

  /// The login `provider` served the conversation with, if any.
  public func login(for provider: ModelLoginProvider) -> String? {
    logins?.first { $0.provider == provider }?.login
  }

  public init(
    owner: String,
    conversation: String,
    project: String? = nil,
    title: String,
    kind: ConversationKind = .chat,
    pinned: Int64? = nil,
    archived: Int64? = nil,
    runState: RunState = .idle,
    unread: Bool = false,
    lastReply: Int64? = nil,
    modelRoute: ModelRoute? = nil,
    thinking: String? = nil,
    activeLeaf: String? = nil,
    folder: String? = nil,
    device: String? = nil,
    bashMode: Bool? = nil,
    failure: String? = nil,
    unsent: UnsentMessage? = nil,
    temporary: TemporaryChat? = nil,
    created: Int64,
    updated: Int64,
    logins: [ConversationLogin]? = nil,
    generatedTitle: String? = nil,
    loadedTools: [String]? = nil
  ) {
    self.loadedTools = loadedTools
    self.owner = owner
    self.conversation = conversation
    self.project = project
    self.title = title
    self.kind = kind
    self.pinned = pinned
    self.archived = archived
    self.runState = runState
    self.unread = unread
    self.lastReply = lastReply
    self.modelRoute = modelRoute
    self.thinking = thinking
    self.activeLeaf = activeLeaf
    self.folder = folder
    self.device = device
    self.bashMode = bashMode
    self.failure = failure
    self.unsent = unsent
    self.temporary = temporary
    self.created = created
    self.updated = updated
    self.logins = logins
    self.generatedTitle = generatedTitle
  }
}
