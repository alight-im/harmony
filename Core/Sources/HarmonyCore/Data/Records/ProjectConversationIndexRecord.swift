import KwiftDB

/// A project's conversation metadata, newest-first in primary-key order.
public struct ProjectConversationIndexRecord: Codable, Sendable, Equatable, HarmonyRecord {
  public var owner: String
  public var project: String
  public var position: String
  public var conversation: ConversationRecord

  public init?(_ conversation: ConversationRecord) {
    guard let project = conversation.project else { return nil }
    owner = conversation.owner
    self.project = project
    position = ConversationIndexRecord.position(for: conversation)
    self.conversation = conversation
  }

  public struct Key: HarmonyKey {
    public typealias Record = ProjectConversationIndexRecord
    public var owner: String
    public var project: String
    public var position: String
    public init(owner: String, project: String, position: String) {
      self.owner = owner
      self.project = project
      self.position = position
    }
    public var values: [Value] { [.text(owner), .text(project), .text(position)] }
  }

  public static var table: HarmonyTable { .projectConversationIndex }
  public var key: Key { Key(owner: owner, project: project, position: position) }
}
