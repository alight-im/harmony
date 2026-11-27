import HarmonyCore
import KwiftDB

/// The database steps of a reply, each one a server-only mutation run on the
/// replication leader (`ReplyMutations`), so they are correct on any member.
///
/// `SyncServer.mutate` is not deduplicated: a call whose outcome is unknown
/// may run twice. Every step is therefore safe to run twice (see the
/// mutations), and only `claim` decides who owns a command.
enum ReplySteps {
  /// Claims `command` if it is still queued and starts its assistant message.
  ///
  /// Returns nil when another worker claimed it first, or when its
  /// conversation or message is gone (the command is then failed).
  static func claim(
    _ command: CommandRecord, reply: String, instance: String, at now: Int64, on server: SyncServer
  ) async throws -> ReplyStart? {
    try await server.call(
      .replyClaim, ReplyClaim(owner: command.owner, command: command.command, reply: reply, instance: instance, at: now),
      answer: ReplyStart?.self)
  }

  /// Appends text to one of the reply's streams.
  static func append(_ text: String, to stream: String, sequence: Int64, on server: SyncServer) async throws {
    try await server.call(.replyAppend, StreamAppend(stream: stream, sequence: sequence, text: text))
  }

  /// Replaces the reply's tool parts and its blocks so far.
  static func parts(
    _ parts: [MessagePart], blocks: [MessageBlock], of start: ReplyStart, at now: Int64, on server: SyncServer
  ) async throws {
    try await server.call(.replyParts, ReplyParts(start: start, parts: parts, blocks: blocks, at: now))
  }

  /// Renews the command's lease.
  static func renew(_ start: ReplyStart, at now: Int64, on server: SyncServer) async throws {
    try await server.call(.replyRenew, LeaseRenewal(start: start, at: now))
  }

  /// Ends the reply: writes its final text into the row, closes its streams,
  /// and settles its command and conversation.
  static func finish(
    _ start: ReplyStart, as ending: ReplyEnding, at now: Int64, on server: SyncServer
  ) async throws {
    var finish = ReplyFinish(start: start, outcome: .cancelled, at: now)
    switch ending {
    case .completed(let text, let usage, let model, let charge):
      finish.outcome = .completed
      finish.text = text
      finish.usage = usage
      finish.model = model
      finish.charge = charge
    case .failed(let reason):
      finish.outcome = .failed
      finish.failure = reason
    case .cancelled:
      break
    }
    try await server.call(.replyFinish, finish)
  }

  /// Completes a queued `stop` command.
  static func completeStop(_ command: CommandRecord, instance: String, at now: Int64, on server: SyncServer) async throws {
    try await server.call(.stopComplete, StopCompletion(owner: command.owner, command: command.command, instance: instance, at: now))
  }
}

extension ReplyFinish {
  init(start: ReplyStart, outcome: Outcome, at: Int64) {
    self.init(start: start, outcome: outcome, text: nil, usage: nil, model: nil, failure: nil, at: at)
  }
}
