import HarmonyCore

/// The last built messages and row of the conversations the app keeps warm
/// (the recent ones, and those opened lately), in memory, so opening one
/// shows it in the first frame instead of waiting for the replica's first
/// snapshot and the tree build.
///
/// It only seeds a ``ConversationModel``; the model's own subscription
/// replaces what it shows as soon as its first snapshot arrives.
@MainActor
enum WarmConversations {
  struct Entry {
    var tree: MessageTree?
    var isSynced = false
    var record: ConversationRecord?
  }

  /// At most this many conversations are held; the least recently stored
  /// goes first.
  static let capacity = 150

  private static var entries: [String: Entry] = [:]
  /// Conversation ids, least recently stored first.
  private static var order: [String] = []

  static func entry(_ id: String) -> Entry? { entries[id] }

  static func store(_ tree: MessageTree, isSynced: Bool, for id: String) {
    update(id) {
      $0.tree = tree
      $0.isSynced = isSynced
    }
  }

  static func store(_ record: ConversationRecord) {
    update(record.conversation) { $0.record = record }
  }

  private static func update(_ id: String, _ change: (inout Entry) -> Void) {
    change(&entries[id, default: Entry()])
    order.removeAll { $0 == id }
    order.append(id)
    while order.count > capacity { entries[order.removeFirst()] = nil }
  }
}
