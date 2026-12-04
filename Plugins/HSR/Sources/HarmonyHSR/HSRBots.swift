// HSR script SDK: Harmony Bot conversations and tasks.
extension HSR {
  /// Direct access to the signed-in account’s Bots through the host.
  public static var bots: HSRBots { HSRBots() }
}

/// The task timeline’s indexed views.
public enum HSRBotFilter: String, Codable, Sendable {
  /// Every assignment.
  case all
  /// Turns queued or already working.
  case running
  /// Tasks with a pending timer.
  case scheduled
}

/// One future wake or a recurring assignment. Times are milliseconds since 1970.
public enum HSRBotSchedule: Codable, Sendable, Equatable {
  /// A single future occurrence.
  case once(at: Int64)
  /// A fixed interval, starting at an instant.
  case interval(minutes: Int64, start: Int64)
  /// A local time in a named time zone.
  case daily(hour: Int, minute: Int, timeZone: String)
  /// Weekdays from Monday (1) through Sunday (7).
  case weekly(days: [Int], hour: Int, minute: Int, timeZone: String)
}

/// The current state of a private Bot thread, without its transcript.
public struct HSRBotStatus: Codable, Sendable, Equatable {
  /// The owner-relative id used for subsequent calls.
  public let id: String
  /// The current display name.
  public let name: String
  /// Whether new turns are allowed.
  public let enabled: Bool
  /// Current reply state.
  public let state: String
  /// A short excerpt of the most recent turn.
  public let preview: String
  /// The worker’s failure, if any.
  public let failure: String?
  /// Optional timer currently in effect.
  public let schedule: HSRBotSchedule?
  /// The next wake in milliseconds since 1970, if enabled.
  public let nextRun: Int64?
  /// The assignment, included only on an explicit read.
  public let instructions: String?

  /// Constructs the host’s account-scoped answer.
  public init(id: String, name: String, enabled: Bool, state: String, preview: String, failure: String?,
              schedule: HSRBotSchedule?, nextRun: Int64?, instructions: String?) {
    self.id = id
    self.name = name
    self.enabled = enabled
    self.state = state
    self.preview = preview
    self.failure = failure
    self.schedule = schedule
    self.nextRun = nextRun
    self.instructions = instructions
  }
}

/// One bounded page from a Bot timeline.
public struct HSRBotPage: Codable, Sendable {
  /// Most recently updated first.
  public let items: [HSRBotStatus]
  /// Continue after this key in the same filter.
  public let next: String?
  /// Constructs a timeline answer.
  public init(items: [HSRBotStatus], next: String?) {
    self.items = items
    self.next = next
  }
}

/// The user-visible part of a Bot message.
public struct HSRBotPost: Codable, Sendable {
  /// Use as a reply target in this thread.
  public let id: String
  /// Message author's role.
  public let role: String
  /// Current delivery state.
  public let state: String
  /// A chunk of the message's plain text.
  public let text: String
  /// The message this post quotes.
  public let replyingTo: String?
  /// Number of attachments.
  public let attachments: Int
  /// Creation time in milliseconds since 1970.
  public let created: Int64
  /// The next page continues this post.
  public let continues: Bool

  /// Builds a response from the trusted host.
  public init(id: String, role: String, state: String, text: String, replyingTo: String?,
              attachments: Int, created: Int64, continues: Bool) {
    self.id = id
    self.role = role
    self.state = state
    self.text = text
    self.replyingTo = replyingTo
    self.attachments = attachments
    self.created = created
    self.continues = continues
  }
}

/// One bounded transcript page.
public struct HSRBotHistory: Codable, Sendable {
  /// Most recent first. Consecutive chunks of a long message share an id.
  public let items: [HSRBotPost]
  /// Continue here for more content.
  public let next: String?

  /// Bundles the host’s results with their cursor.
  public init(items: [HSRBotPost], next: String?) {
    self.items = items
    self.next = next
  }
}

/// Requests sent over Harmony’s existing HSR host ABI. The host chooses the account.
public enum HSRBotAction: Codable, Sendable {
  /// Retrieve one page.
  case list(HSRBotFilter, after: String?)
  /// Retrieve a task or the Chat Bot.
  case read(String)
  /// Read one Bot's active conversation.
  case history(String, after: String?)
  /// Create and start a task.
  case start(name: String, instructions: String, schedule: HSRBotSchedule?)
  /// Change a saved definition.
  case edit(String, name: String?, instructions: String?, enabled: Bool?)
  /// Replace or clear a timer.
  case schedule(String, HSRBotSchedule?)
  /// Continue a thread.
  case message(String, String, replyingTo: String?)
  /// Request cancellation of the current turn.
  case stop(String)
}

/// Works directly with Harmony’s reply worker and durable scheduler.
public struct HSRBots: Sendable {
  /// Lists tasks without loading their histories.
  public func tasks(_ filter: HSRBotFilter = .all, after: String? = nil) throws -> HSRBotPage {
    try call(.list(filter, after: after))
  }

  /// Reads a task, or the Chat Bot by default. Nil means it has not been created.
  public func read(_ id: String = "chat") throws -> HSRBotStatus? {
    try call(.read(id))
  }

  /// Reads the newest messages, then older ones at each returned cursor.
  public func history(_ id: String = "chat", after: String? = nil) throws -> HSRBotHistory {
    try call(.history(id, after: after))
  }

  /// Starts an independent turn immediately and optionally repeats it.
  public func start(name: String, instructions: String, schedule: HSRBotSchedule? = nil) throws -> String {
    try call(.start(name: name, instructions: instructions, schedule: schedule))
  }

  /// Changes only the supplied settings. Disabling a Bot prevents new turns.
  public func edit(_ id: String, name: String? = nil, instructions: String? = nil, enabled: Bool? = nil) throws {
    let _: Bool = try call(.edit(id, name: name, instructions: instructions, enabled: enabled))
  }

  /// Replaces the schedule. Pass nil to cancel future wakes.
  public func schedule(_ id: String, on schedule: HSRBotSchedule?) throws {
    let _: Bool = try call(.schedule(id, schedule))
  }

  /// Sends a message to the selected Bot, steering the current turn when busy.
  @discardableResult
  public func message(_ text: String, to id: String = "chat", replyingTo: String? = nil) throws -> String {
    try call(.message(id, text, replyingTo: replyingTo))
  }

  /// Stops a turn without removing its timer.
  public func stop(_ id: String) throws -> Bool { try call(.stop(id)) }

  private func call<T: Decodable>(_ action: HSRBotAction) throws -> T {
    try HSRRemoteCall.call(plugin: "HSR", operation: "bots.perform", request: action, as: T.self)
  }
}
