/// One row of the `librarian_asks` table: a request a Work script made of the
/// librarian through `HSR.librarian.ask`, and its answer (docs/DATA.md,
/// Asking the librarian).
public struct LibrarianAskRecord: Codable, Sendable, Equatable {
  /// Where an ask stands.
  public enum State: String, Codable, Sendable {
    /// Waiting for an instance to take it.
    case queued
    /// An instance's librarian is working on it.
    case answering
    /// `answer` holds the answer.
    case answered
    /// `failure` says why there is no answer.
    case failed
  }

  public var owner: String
  /// The ask's id, made by the caller.
  public var ask: String
  /// The conversation whose script asked; nil when none did.
  public var conversation: String?
  /// What was asked, in plain words.
  public var request: String
  public var state: State
  /// The answer, once `state` is `answered`.
  public var answer: LibrarianAnswer?
  /// Why it failed, once `state` is `failed`.
  public var failure: String?
  /// The instance answering it.
  public var instance: String?
  public var created: Int64
  public var updated: Int64

  public init(
    owner: String, ask: String, conversation: String?, request: String, state: State,
    answer: LibrarianAnswer? = nil, failure: String? = nil, instance: String? = nil, created: Int64, updated: Int64
  ) {
    self.owner = owner
    self.ask = ask
    self.conversation = conversation
    self.request = request
    self.state = state
    self.answer = answer
    self.failure = failure
    self.instance = instance
    self.created = created
    self.updated = updated
  }
}
