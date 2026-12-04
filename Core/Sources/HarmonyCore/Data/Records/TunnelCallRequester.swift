/// Whose request a tunnel call carries out, as the server established it
/// when it added the call (docs/DATA.md, Tunnel).
///
/// A call's row always belongs to the account whose computer runs it. That
/// alone does not say the account's own person asked: a service acting under
/// a delegation also works in the account's rows. A computer lends what is
/// its person's alone, such as a sign-in kept on it, only to ``account``.
public enum TunnelCallRequester: String, Codable, Sendable, Equatable {
  /// The account itself: a session signed in as the account, or a
  /// conversation of its own.
  case account
  /// Another service, acting for someone under a delegation the account's
  /// sign-ins on its computers are no part of (docs/HOOKS.md).
  case delegate
  /// The person's Bot: its thread, a task or a sub-agent under one. The
  /// account's own model, which gets its folder and HSR's own functions and
  /// none of the person's standing (docs/DATA.md, Bots).
  case bot
}

extension TunnelCallRequester {
  /// How many parents of a sub-agent are followed to the conversation that
  /// started it. Deeper than this, the requester counts as not established.
  public static let deepestParent = 16

  /// Who the calls of `conversation` are made for, or nil when that cannot
  /// be established: the conversation or its review is gone, or it is
  /// nested deeper than ``deepestParent``.
  ///
  /// A sub-agent's calls are made for whoever its first parent works for. A
  /// review session's are made for whoever asked for the review: the
  /// account, or the service whose hook started it.
  public static func of(conversation: String, owner: String, rows: HarmonyRows) async throws -> TunnelCallRequester? {
    var next = conversation
    for _ in 0...deepestParent {
      guard !next.isEmpty,
        let record = try await rows.find(ConversationRecord.Key(owner: owner, conversation: next))
      else { return nil }
      if let review = record.review {
        guard let found = try await rows.find(CodeReviewRecord.Key(owner: owner, review: review)) else { return nil }
        return found.origin == nil ? .account : .delegate
      }
      guard let parent = record.parent else { return .account }
      next = parent
    }
    return nil
  }
}
