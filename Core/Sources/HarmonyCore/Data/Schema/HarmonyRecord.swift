import KwiftDB

/// A row type of one of Harmony's tables.
///
/// The record names its table and its primary key, so code reads and writes
/// rows by type: `rows.find(ConversationRecord.Key(owner:conversation:))`,
/// `rows.save(record)`.
public protocol HarmonyRecord: Codable, Sendable {
  associatedtype Key: HarmonyKey where Key.Record == Self
  /// The table holding rows of this type.
  static var table: HarmonyTable { get }
  /// This row's primary key.
  var key: Key { get }
}

/// The primary key of a `HarmonyRecord`.
public protocol HarmonyKey: Hashable, Sendable {
  associatedtype Record: HarmonyRecord where Record.Key == Self
  /// The key's values, in the table's primary-key column order.
  var values: [Value] { get }
}

extension ProjectRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ProjectRecord
    public var owner: String
    public var project: String
    public init(owner: String, project: String) { self.owner = owner; self.project = project }
    public var values: [Value] { [.text(owner), .text(project)] }
  }
  public static var table: HarmonyTable { .projects }
  public var key: Key { Key(owner: owner, project: project) }
}

extension ConversationRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ConversationRecord
    public var owner: String
    public var conversation: String
    public init(owner: String, conversation: String) { self.owner = owner; self.conversation = conversation }
    public var values: [Value] { [.text(owner), .text(conversation)] }
  }
  public static var table: HarmonyTable { .conversations }
  public var key: Key { Key(owner: owner, conversation: conversation) }
}

extension MessageRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = MessageRecord
    public var owner: String
    public var conversation: String
    public var message: String
    public init(owner: String, conversation: String, message: String) {
      self.owner = owner
      self.conversation = conversation
      self.message = message
    }
    public var values: [Value] { [.text(owner), .text(conversation), .text(message)] }
  }
  public static var table: HarmonyTable { .messages }
  public var key: Key { Key(owner: owner, conversation: conversation, message: message) }
}

extension CommandRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = CommandRecord
    public var owner: String
    public var command: String
    public init(owner: String, command: String) { self.owner = owner; self.command = command }
    public var values: [Value] { [.text(owner), .text(command)] }
  }
  public static var table: HarmonyTable { .commands }
  public var key: Key { Key(owner: owner, command: command) }
}

extension PreferencesRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = PreferencesRecord
    public var owner: String
    public init(owner: String) { self.owner = owner }
    public var values: [Value] { [.text(owner)] }
  }
  public static var table: HarmonyTable { .preferences }
  public var key: Key { Key(owner: owner) }
}

extension RecordingRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = RecordingRecord
    public var owner: String
    public init(owner: String) { self.owner = owner }
    public var values: [Value] { [.text(owner)] }
  }
  public static var table: HarmonyTable { .recordings }
  public var key: Key { Key(owner: owner) }
}

extension ProviderRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ProviderRecord
    public var provider: String
    public init(provider: String) { self.provider = provider }
    public var values: [Value] { [.text(provider)] }
  }
  public static var table: HarmonyTable { .providers }
  public var key: Key { Key(provider: provider) }
}

extension PromptCacheRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = PromptCacheRecord
    public var owner: String
    public var model: String
    public init(owner: String, model: String) { self.owner = owner; self.model = model }
    public var values: [Value] { [.text(owner), .text(model)] }
  }
  public static var table: HarmonyTable { .promptCaches }
  public var key: Key { Key(owner: owner, model: model) }
}

extension FolderInstructionsRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = FolderInstructionsRecord
    public var owner: String
    public var conversation: String
    public init(owner: String, conversation: String) { self.owner = owner; self.conversation = conversation }
    public var values: [Value] { [.text(owner), .text(conversation)] }
  }
  public static var table: HarmonyTable { .folderInstructions }
  public var key: Key { Key(owner: owner, conversation: conversation) }
}

extension DeviceLogRecord: HarmonyRecord {
  public struct Key: HarmonyKey, Codable {
    public typealias Record = DeviceLogRecord
    public var owner: String
    public var device: String
    public var entry: String
    public init(owner: String, device: String, entry: String) {
      self.owner = owner
      self.device = device
      self.entry = entry
    }
    public var values: [Value] { [.text(owner), .text(device), .text(entry)] }
  }
  public static var table: HarmonyTable { .deviceLogs }
  public var key: Key { Key(owner: owner, device: device, entry: entry) }
}
