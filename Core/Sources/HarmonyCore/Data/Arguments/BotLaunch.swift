/// Saves and starts an Agent Bot as one owner-scoped mutation.
public struct BotLaunch: Codable, Sendable {
  /// Its definition and the request timestamp.
  public let definition: BotSave
  /// A stable command id, retained when the request is retried.
  public let command: String
  /// An optional schedule for subsequent runs.
  public let schedule: TimerSchedule?

  /// Describes a task to begin immediately.
  public init(_ definition: BotSave, command: String, schedule: TimerSchedule? = nil) {
    self.definition = definition
    self.command = command
    self.schedule = schedule
  }
}

/// The fields to change. Editing the Chat Bot creates its profile if absent.
public struct BotEdit: Codable, Sendable {
  /// Account-relative identifier.
  public let bot: String
  /// Replacement display name.
  public let name: String?
  /// Replacement assignment or Chat Bot guidance.
  public let instructions: String?
  /// Whether to accept future turns.
  public let enabled: Bool?
  /// Edit time in milliseconds since 1970.
  public let at: Int64

  /// Applies only the supplied fields to the latest definition on the server.
  public init(_ bot: String, name: String? = nil, instructions: String? = nil, enabled: Bool? = nil, at: Int64) {
    self.bot = bot
    self.name = name
    self.instructions = instructions
    self.enabled = enabled
    self.at = at
  }
}

/// Adds, replaces, or removes a timer on one Agent Bot.
public struct BotSchedule: Codable, Sendable {
  /// The Agent Bot id.
  public let bot: String
  /// Nil clears the timer.
  public let schedule: TimerSchedule?
  /// Mutation time, in milliseconds since 1970.
  public let at: Int64

  /// Targets a Bot belonging to the caller.
  public init(bot: String, schedule: TimerSchedule?, at: Int64) {
    self.bot = bot
    self.schedule = schedule
    self.at = at
  }
}
