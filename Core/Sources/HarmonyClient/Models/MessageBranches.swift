import HarmonyCore

/// A message's place among the alternatives that share its parent: the
/// versions an edit or a retry made.
public struct BranchPosition: Sendable, Equatable {
  /// The ids of every version, oldest first, this message included.
  public var versions: [String]
  /// This message's index in ``versions``.
  public var index: Int

  /// Whether there is more than one version to choose from.
  public var hasAlternatives: Bool { versions.count > 1 }
}

/// One message of the branch the conversation shows.
public struct ChatMessage: Sendable, Equatable, Identifiable {
  /// The stored message, with a streaming reply's text and thinking so far.
  public var record: MessageRecord
  /// Where it sits among its alternatives.
  public var position: BranchPosition

  public var id: String { record.message }
  public var role: MessageRole { record.role }
  public var text: String { record.text }
  public var thinking: String? { record.thinking }
  /// Tool calls and results, in the order they happened.
  public var parts: [MessagePart] { record.parts }
  public var attachments: [AttachmentRecord] { record.attachments }
  /// Whether the reply is still being written.
  public var isStreaming: Bool { record.state == .streaming }
  /// Why a failed reply failed.
  public var failure: String? { record.failure }
  /// Whether it holds only events the conversation does not show.
  var showsNothing: Bool { record.showsNothing }
}

private extension MessageRecord {
  var showsNothing: Bool {
    role == .system && !parts.isEmpty && parts.allSatisfy { $0.event?.isShown == false }
  }
}

/// The messages of a conversation as a tree: each message points at its
/// parent, and an edit or retry adds a sibling.
struct MessageTree: Sendable {
  private let byID: [String: MessageRecord]
  private let children: [String?: [MessageRecord]]

  /// Budget the variable-sized payloads as well as both record indexes.
  let cacheCost: Int
  /// Most conversations have no hidden system rows. Avoid filtering and
  /// copying their full history for every read of the transcript.
  let includesHiddenEvents: Bool

  init(_ records: [MessageRecord]) {
    var bytes = records.count * (2 * MemoryLayout<MessageRecord>.stride + 256)
    for record in records {
      bytes += record.text.utf8.count + (record.thinking?.utf8.count ?? 0)
      for part in record.parts {
        bytes += MemoryLayout<MessagePart>.stride + part.input.utf8.count + (part.output?.utf8.count ?? 0)
      }
      for block in record.blocks {
        bytes += MemoryLayout<MessageBlock>.stride + (block.text?.utf8.count ?? 0) + (block.signature?.utf8.count ?? 0)
      }
    }
    cacheCost = bytes
    includesHiddenEvents = records.contains(where: \.showsNothing)
    byID = Dictionary(records.map { ($0.message, $0) }, uniquingKeysWith: { _, latest in latest })
    let sorted = records.sorted { ($0.created, $0.message) < ($1.created, $1.message) }
    children = Dictionary(grouping: sorted, by: \.parent)
  }

  /// Builds the tree away from the caller's actor, so a long conversation's
  /// update never holds up the main actor.
  @concurrent static func building(_ records: [MessageRecord]) async -> MessageTree {
    MessageTree(records)
  }

  /// The messages from the root to the conversation's current leaf.
  ///
  /// The path ends at `activeLeaf` and then follows the newest child of each
  /// message, so a reply the worker adds below the leaf shows up without the
  /// leaf being moved. When `skipTrailingFailed` is true (a reply is queued or
  /// running for `activeLeaf`), do not descend into a prior `.failed` attempt
  /// left by recovery so the waiting indicator shows instead.
  func visible(activeLeaf: String?, skipTrailingFailed: Bool = false) -> [ChatMessage] {
    let start = activeLeaf.flatMap { byID[$0] } ?? byID.values.max { ($0.created, $0.message) < ($1.created, $1.message) }
    guard let start else { return [] }
    var path = [start]
    var seen: Set<String> = [start.message]
    while let parent = path.last?.parent, let record = byID[parent], seen.insert(record.message).inserted {
      path.append(record)
    }
    path.reverse()
    while let next = children[path.last?.message]?.last, seen.insert(next.message).inserted {
      if skipTrailingFailed && next.state == .failed { break }
      path.append(next)
    }
    return path.map { ChatMessage(record: $0, position: position(of: $0)) }
  }

  func contains(_ message: String) -> Bool { byID[message] != nil }

  /// The ids of the messages that follow `parent`, oldest first.
  func versions(after parent: String?) -> [String] { (children[parent] ?? []).map(\.message) }

  /// The id of the message at the end of the branch that goes through `message`.
  func leaf(below message: String) -> String {
    var current = message
    var seen: Set<String> = [message]
    while let next = children[current]?.last, seen.insert(next.message).inserted { current = next.message }
    return current
  }

  private func position(of record: MessageRecord) -> BranchPosition {
    let versions = (children[record.parent] ?? []).map(\.message)
    return BranchPosition(versions: versions, index: versions.firstIndex(of: record.message) ?? 0)
  }
}
