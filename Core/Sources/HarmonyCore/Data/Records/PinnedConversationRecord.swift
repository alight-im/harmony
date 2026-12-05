import KwiftDB

/// Only active pins have an entry. Their order is independent of the last reply.
struct PinnedConversationRecord: Codable, Sendable, Equatable, HarmonyRecord {
  let owner: String
  let position: String
  let conversation: ConversationRecord

  init?(_ record: ConversationRecord) {
    guard record.isListed, record.archived == nil, let pinned = record.pinned else { return nil }
    owner = record.owner
    position = ConversationIndexRecord.position(at: pinned, id: record.conversation)
    conversation = record
  }

  struct Key: HarmonyKey {
    typealias Record = PinnedConversationRecord
    let owner: String
    let position: String
    var values: [Value] { [.text(owner), .text(position)] }
  }

  static var table: HarmonyTable { .pinnedConversations }
  var key: Key { Key(owner: owner, position: position) }
}
