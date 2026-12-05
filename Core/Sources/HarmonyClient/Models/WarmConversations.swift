import HarmonyCore

/// Private, account-scoped history of completed replies. Live streams
/// and speculative sends must never enter this store.
@MainActor
public protocol ConfirmedReplyStore: AnyObject {
  /// The verified personal account bound to this store.
  var owner: String { get }
  /// Complete, visible text records in this application's personal store.
  func replies(in conversation: String) throws -> [MessageRecord]
  /// Reflect a confirmed live window, never a speculative replica snapshot.
  func record(_ messages: [MessageRecord], in conversation: ConversationRecord) throws
  /// Observe when a chat first becomes eligible and when a private read changes.
  func observe(_ id: String, onChange: @escaping @MainActor (ReplyWindowChange) -> Void) -> Int
  /// End a single window subscription.
  func stopObserving(_ key: Int)
}

/// Remote imports cannot authorize local saves. An account with two
/// devices must never replay one device's old history over the other.
public enum ReplyWindowChange: Sendable {
  case enteredRecentChats
  case privateRecordsChanged
}

extension HarmonyConnection {
  /// Bind only after verifying the server, account and active selection.
  @MainActor
  public func bindReplies(to store: any ConfirmedReplyStore) {
    warmConversations.replyStore = store
  }
}

/// The last built messages and row of the conversations the app keeps warm
/// (the recent ones, and those opened lately), in memory, so opening one
/// shows it in the first frame instead of waiting for the replica's first
/// snapshot and the tree build.
///
/// It only seeds a ``ConversationModel``; the model's own subscription
/// replaces what it shows as soon as its first snapshot arrives.
@MainActor
final class WarmConversations {
  weak var replyStore: (any ConfirmedReplyStore)?
  private let byteLimit: Int
  private var used = 0
  nonisolated init(byteLimit: Int = 12 * 1024 * 1024) { self.byteLimit = byteLimit }

  func removeAll() {
    entries.removeAll()
    order.removeAll()
    used = 0
  }

  struct Entry {
    var tree: MessageTree?
    var isSynced = false
    /// The archived snapshot ``tree`` was built from, or nil when it was
    /// built from rows.
    var coldSHA256: String?
    var record: ConversationRecord?
  }

  /// At most this many conversations are held; the least recently stored
  /// goes first.
  static let capacity = 32

  private var entries: [String: Entry] = [:]
  /// Conversation ids, least recently stored first.
  private var order: [String] = []

  func entry(_ id: String) -> Entry? { entries[id] }

  func store(_ tree: MessageTree, isSynced: Bool, coldSHA256: String? = nil, for id: String) {
    guard tree.cacheCost <= byteLimit else {
      remove(id)
      return
    }
    update(id) {
      $0.tree = tree
      $0.isSynced = isSynced
      $0.coldSHA256 = coldSHA256
    }
  }

  func store(_ record: ConversationRecord) {
    update(record.conversation) { $0.record = record }
  }

  private func update(_ id: String, _ change: (inout Entry) -> Void) {
    used -= entries[id]?.tree?.cacheCost ?? 0
    change(&entries[id, default: Entry()])
    used += entries[id]?.tree?.cacheCost ?? 0
    order.removeAll { $0 == id }
    order.append(id)
    while order.count > Self.capacity || used > byteLimit {
      remove(order[0])
    }
  }

  private func remove(_ id: String) {
    order.removeAll { $0 == id }
    used -= entries.removeValue(forKey: id)?.tree?.cacheCost ?? 0
  }
}
