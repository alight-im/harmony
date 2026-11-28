/// What the worker is asked to do.
public enum CommandKind: String, Codable, Sendable {
  /// Answer the user message `message` in `conversation`.
  case reply
  /// Stop the conversation's running reply.
  case stop
  /// Name the conversation again from its current branch, asked for by the
  /// person (docs/DATA.md, Titles).
  case title
}

/// Where a command is.
public enum CommandState: String, Codable, Sendable {
  case queued
  case running
  case completed
  case failed
}

/// One row of the `commands` table: a request for the server's worker.
public struct CommandRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// The command id, a lowercase UUID the app made.
  public var command: String
  public var kind: CommandKind
  public var conversation: String
  /// The user message to answer, for `reply`.
  public var message: String?
  public var modelRoute: ModelRoute?
  public var thinking: String?
  public var state: CommandState
  public var failure: String?
  /// The server instance running the command, while `running`.
  public var instance: String?
  /// When that instance last confirmed it is still running the command.
  public var lease: Int64?
  public var created: Int64
  public var updated: Int64

  public var id: String { command }

  public init(
    owner: String,
    command: String,
    kind: CommandKind,
    conversation: String,
    message: String? = nil,
    modelRoute: ModelRoute? = nil,
    thinking: String? = nil,
    state: CommandState = .queued,
    failure: String? = nil,
    instance: String? = nil,
    lease: Int64? = nil,
    created: Int64,
    updated: Int64
  ) {
    self.owner = owner
    self.command = command
    self.kind = kind
    self.conversation = conversation
    self.message = message
    self.modelRoute = modelRoute
    self.thinking = thinking
    self.state = state
    self.failure = failure
    self.instance = instance
    self.lease = lease
    self.created = created
    self.updated = updated
  }
}
