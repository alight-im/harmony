import Foundation
import HarmonyCore

/// Arguments of `harmony-reply-claim`.
struct ReplyClaim: Codable, Sendable {
  var owner: String
  var command: String
  /// The new assistant message's id.
  var reply: String
  var instance: String
  var at: Int64
}

/// Arguments of `harmony-reply-append`.
struct StreamAppend: Codable, Sendable {
  var stream: String
  /// The chunk's place in the stream, from zero.
  var sequence: Int64
  var text: String
}

/// Arguments of `harmony-reply-parts`.
struct ReplyParts: Codable, Sendable {
  var start: ReplyStart
  var parts: [MessagePart]
  /// The reply's blocks so far, in order; nil leaves the row's as they are.
  var blocks: [MessageBlock]?
  var at: Int64
}

/// Arguments of `harmony-reply-renew`.
struct LeaseRenewal: Codable, Sendable {
  var start: ReplyStart
  var at: Int64
}

/// How a reply ended, as `harmony-reply-finish` takes it.
struct ReplyFinish: Codable, Sendable {
  enum Outcome: String, Codable, Sendable { case completed, failed, cancelled }

  var start: ReplyStart
  var outcome: Outcome
  /// The provider's final text, used only when nothing streamed.
  var text: String?
  var usage: MessageUsage?
  var model: ModelRoute?
  /// What the reply costs its account; nil when it is not charged.
  var charge: AccountCharge?
  var failure: String?
  var at: Int64
}

/// Arguments of `harmony-reply-recover`.
struct Recovery: Codable, Sendable {
  /// Also requeue every command marked as this instance's, when given.
  var instance: String?
  /// How old a lease may get, in milliseconds.
  var expiry: Int64
  var now: Int64
}

/// Arguments of `harmony-stop-complete`.
struct StopCompletion: Codable, Sendable {
  var owner: String
  var command: String
  var instance: String
  var at: Int64
}

/// Arguments of `harmony-session-save`: one transcript's snapshot.
struct SessionSnapshot: Codable, Sendable {
  var session: String
  /// The transcript, encoded by Kten.
  var kten: Data
}
