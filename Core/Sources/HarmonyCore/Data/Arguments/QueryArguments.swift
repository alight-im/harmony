import AlightPaperKit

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

/// A page of 50 titles and a chronological cursor. Page one also includes
/// up to 50 active pins, including those outside its chronological window.
public struct ConversationPage: Codable, Sendable, Equatable {
  public var conversations: [ConversationRecord]
  public var next: String?

  public init(conversations: [ConversationRecord], next: String?) {
    self.conversations = conversations
    self.next = next
  }
}

/// The arguments of `harmony-app-functions` (docs/DATA.md, App functions).
public struct AppFunctionsQuery: Codable, Sendable, Equatable {
  /// The most functions one page holds.
  public static let pageSize = 100

  public var app: String
  /// The version; nil for the published one.
  public var version: String?
  /// The group, by the name it loads with (`HSRAWS.EC2`); empty for the
  /// ungrouped functions, nil for every function.
  public var group: String?
  /// Words every function found holds in its name or description.
  public var search: String?
  /// The page after this cursor, from the last page's `next`.
  public var after: String?

  public init(app: String, version: String? = nil, group: String? = nil, search: String? = nil, after: String? = nil) {
    self.app = app
    self.version = version
    self.group = group
    self.search = search
    self.after = after
  }
}

/// One page of an App's functions.
public struct AppFunctionsPage: Codable, Sendable, Equatable {
  public var functions: [AppDetails.Function]
  /// The cursor of the next page; nil on the last.
  public var next: String?
  /// How many functions match in all.
  public var total: Int

  public init(functions: [AppDetails.Function], next: String?, total: Int) {
    self.functions = functions
    self.next = next
    self.total = total
  }
}
