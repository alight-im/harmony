import Foundation

/// The part of an unfinished reply one server sends another so that a
/// takeover keeps it.
public struct ReplyCopy: Sendable, Codable, Equatable {
  /// The sender's leadership term. A member that has seen a later one refuses,
  /// so a leader that was replaced cannot show anything more.
  public var term: UInt64
  public var owner: String
  public var reply: String
  /// The number of the first event in `frames`.
  public var from: Int
  /// The events as ``ReplyFrame`` bytes.
  public var frames: Data

  public init(term: UInt64, owner: String, reply: String, from: Int, frames: Data) {
    self.term = term
    self.owner = owner
    self.reply = reply
    self.from = from
    self.frames = frames
  }
}

/// An unfinished reply as a member holds it.
public struct HeldReply: Sendable, Codable, Equatable {
  public var owner: String
  public var reply: String
  /// Its events from the first one, as ``ReplyFrame`` bytes.
  public var frames: Data

  public init(owner: String, reply: String, frames: Data) {
    self.owner = owner
    self.reply = reply
    self.frames = frames
  }
}

/// Another server of the group.
public protocol ReplyMember: Sendable {
  /// Makes the copy durable and answers how many of the reply's events this
  /// member then holds. An answer short of the copy's end means it lacks
  /// earlier events and wants them sent from there.
  func keep(_ copy: ReplyCopy) async throws -> Int
  /// Every unfinished reply held. Asking is also taking over: from then on
  /// copies from an earlier term are refused.
  func held(term: UInt64) async throws -> [HeldReply]
  /// Forgets a reply that was saved.
  func drop(_ reply: String, of owner: String, term: UInt64) async throws
}

/// The other servers that keep a copy of each unfinished reply. A reply's
/// events are shown to devices only once a majority of the group, the writing
/// server included, has them on disk: what a committed database write gives.
public struct ReplyGroup: Sendable {
  public var others: [any ReplyMember]
  /// The writing server's leadership term.
  public var term: @Sendable () async -> UInt64

  public init(others: [any ReplyMember], term: @escaping @Sendable () async -> UInt64) {
    self.others = others
    self.term = term
  }

  /// A server that runs alone.
  public static let alone = ReplyGroup(others: [], term: { 0 })

  /// How many of the others make a majority together with this server.
  var needed: Int { (others.count + 1) / 2 }
}
