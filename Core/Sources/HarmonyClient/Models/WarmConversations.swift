import HarmonyCore

/// The last built messages and row of the conversations the app keeps warm
/// (the recent ones, and those opened lately), in memory, so opening one
/// shows it in the first frame instead of waiting for the replica's first
/// snapshot and the tree build.
///
/// It only seeds a ``ConversationModel``; the model's own subscription
/// replaces what it shows as soon as its first snapshot arrives.
///
/// Each ``HarmonyConnection`` owns one (``HarmonyConnection/warmConversations``),
/// so what is warm always comes from the same replica and account as the
/// model it seeds. A cache shared by every connection in the process handed
/// one replica's conversation to another: a new chat whose id was warm from
/// elsewhere looked as if it already existed, and its first send then went
/// out without creating the conversation.
@MainActor
final class WarmConversations {
  struct Entry {
    var tree: MessageTree?
    var isSynced = false
    var record: ConversationRecord?
  }

  /// At most this many conversations are held; the least recently stored
  /// goes first.
  static let capacity = 150

  private var entries: [String: Entry] = [:]
  /// Conversation ids, least recently stored first.
  private var order: [String] = []

  /// An empty cache. Nonisolated so a connection can make its own wherever
  /// it is created.
  nonisolated init() {}

  func entry(_ id: String) -> Entry? { entries[id] }

  func store(_ tree: MessageTree, isSynced: Bool, for id: String) {
    update(id) {
      $0.tree = tree
      $0.isSynced = isSynced
    }
  }

  func store(_ record: ConversationRecord) {
    update(record.conversation) { $0.record = record }
  }

  private func update(_ id: String, _ change: (inout Entry) -> Void) {
    change(&entries[id, default: Entry()])
    order.removeAll { $0 == id }
    order.append(id)
    while order.count > Self.capacity { entries[order.removeFirst()] = nil }
  }
}
