import KwiftDB

/// Compact server state, excluding unsent messages, attachments and login metadata.
public struct BotThreadStatus: Codable, Equatable, Sendable {
  /// The current turn’s progress.
  public let runState: RunState
  /// The latest error, when the turn failed.
  public let failure: String?
  /// Time of the last thread activity in milliseconds since 1970.
  public let updated: Int64

  init(_ thread: ConversationRecord) {
    runState = thread.runState
    failure = thread.failure.map { String($0.prefix(512)) }
    updated = thread.updated
  }
}

/// A task’s current position in the Bot timeline.
public struct BotTask: Codable, Equatable, Sendable, Identifiable {
  /// The saved Bot. List queries omit instructions. Read its status before editing.
  public let bot: BotRecord
  /// Its thread, including the latest run state and failure.
  public let conversation: BotThreadStatus?
  /// A short plain-text excerpt of the latest message or assignment.
  public let preview: String
  /// The next scheduled occurrence in milliseconds since 1970, if enabled.
  public let nextRun: Int64?
  /// The attached schedule, including one held while paused.
  public let schedule: TimerSchedule?
  /// Stable across edits and repeated runs.
  public var id: String { bot.bot }
}

/// Each filter has a separate cursor range, newest first.
public enum BotTaskFilter: String, Codable, Hashable, Sendable, CaseIterable {
  /// All Agent Bots including paused ones.
  case all
  /// Queued and running turns.
  case running
  /// Tasks with an active timer.
  case scheduled
}

/// One bounded page of Bot activity for the signed-in account.
public struct BotTaskPage: Codable, Sendable, Equatable {
  /// Most recently updated first.
  public let items: [BotTask]
  /// Continue after this key in the same filter. Nil ends the timeline.
  public let next: String?
}

/// A cursor into one Bot timeline.
public struct BotTaskQuery: Codable, Sendable {
  /// Last entry of the previous page.
  public let after: String?
  /// Which timeline to read.
  public let filter: BotTaskFilter
  /// Selects one page in one account.
  public init(after: String? = nil, filter: BotTaskFilter = .all) {
    self.after = after
    self.filter = filter
  }
}

/// One definition or its schedule, addressed only within the caller's account.
public struct BotTarget: Codable, Sendable {
  /// The owner-relative id.
  public let bot: String
  /// Selects a Bot.
  public init(_ bot: String) { self.bot = bot }
}

/// A position in one Bot's private conversation.
public struct BotHistoryQuery: Codable, Sendable {
  /// Account-relative Bot id.
  public let bot: String
  /// Opaque cursor received from the preceding page.
  public let after: String?

  /// Starts with the newest message unless a cursor is supplied.
  public init(_ bot: String, after: String? = nil) {
    self.bot = bot
    self.after = after
  }
}

/// One visible message or part of a long message. Tool payloads, thinking and
/// attachment storage keys remain outside the text transcript.
public struct BotPost: Codable, Sendable, Equatable {
  /// Message identifier for replies.
  public let id: String
  /// Author of the message.
  public let role: MessageRole
  /// Delivery state at the time of this read.
  public let state: DeliveryState
  /// Text, in reading order within this message.
  public let text: String
  /// Original message id when this post quotes another.
  public let replyingTo: String?
  /// Number of attached files.
  public let attachments: Int
  /// Time of creation in milliseconds since 1970.
  public let created: Int64
  /// True when more text for this message begins the next page.
  public let continues: Bool
}

/// A bounded, newest-first conversation page.
public struct BotHistoryPage: Codable, Sendable, Equatable {
  /// Visible posts, most recent first. Consecutive chunks have the same id.
  public let items: [BotPost]
  /// Continue here for the rest of the text or older messages.
  public let next: String?
}

/// A small ordered reference, updated with its conversation and timer.
struct TaskPosition: HarmonyRecord {
  struct Key: HarmonyKey {
    typealias Record = TaskPosition
    let owner: String
    let filter: BotTaskFilter
    let position: String
    var values: [Value] { [.text(owner), .text(filter.rawValue), .text(position)] }
  }

  static var table: HarmonyTable { .botTasks }
  var key: Key { Key(owner: owner, filter: filter, position: position) }
  let owner: String
  let filter: BotTaskFilter
  let position: String
  let bot: String

  init(_ record: ConversationRecord, bot: String, filter: BotTaskFilter) {
    owner = record.owner
    self.bot = bot
    self.filter = filter
    position = ConversationIndexRecord.position(for: record)
  }
}
