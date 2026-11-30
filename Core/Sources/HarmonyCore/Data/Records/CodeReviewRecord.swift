import Foundation

/// One row of `code_reviews`: one review of one change, from its request to
/// its publication (docs/REVIEW.md, The pipeline).
public struct CodeReviewRecord: Codable, Sendable, Equatable, Identifiable {
  /// Where a review is. It only moves forward, and `failed` can follow any
  /// state but `published`.
  public enum State: String, Codable, Sendable, CaseIterable {
    /// Asked for; the worker fetches the change from its adapter.
    case requested
    /// The reviewer sessions are working.
    case reviewing
    /// The final review session is working.
    case judging
    /// The decision is being written back through the adapter.
    case publishing
    /// Done: the adapter published the decision, or found it superseded.
    case published
    case failed

    /// Whether nothing more happens to a review in this state.
    public var isFinal: Bool { self == .published || self == .failed }
  }

  /// The most adapter call attempts for one step.
  public static let maximumAttempts: Int64 = 5
  /// The waits before attempts 2 to 5, in milliseconds.
  public static let retryDelays: [Int64] = [30_000, 120_000, 480_000, 1_920_000]
  /// How long an adapter call may take, in seconds.
  public static let callTimeout: Int64 = 300
  /// How long a review may take from its request, in milliseconds: 6 hours.
  public static let longestReview: Int64 = 6 * 3_600_000
  /// How many times the final review is sent back an unreadable answer.
  public static let judgeRetries = 1

  public var owner: String
  public var review: String
  public var system: String
  public var repository: String
  public var change: String
  /// The revision reviewed; nil until the snapshot.
  public var revision: String?
  /// The change's title; the change's reference until the snapshot.
  public var title: String
  public var url: String?
  public var snapshot: ChangeSnapshot?
  /// The Work folder (`work_folders.folder`) the review runs in.
  public var folder: String
  public var reviewers: [ReviewerChoice]
  public var judge: ReviewerChoice
  public var state: State
  public var sessions: [ReviewSession]
  public var reports: [ReviewerReport]
  public var decision: ReviewDecision?
  public var publication: ReviewPublication?
  /// The adapter call out (a `tunnel_calls` id); nil when none is.
  public var call: String?
  /// Failed attempts of the current step's adapter call.
  public var attempts: Int64
  /// When the current step may be tried again; nil when it may now.
  public var due: Int64?
  /// How many times the final review was sent back an unreadable answer.
  public var judgeRetries: Int64
  /// Why the review waits, such as an offline computer; nil when it does not.
  public var waiting: String?
  public var failure: String?
  /// Who asked, for a review another Alight service asked for through the
  /// review hook (docs/HOOKS.md); nil for one the person asked for.
  public var origin: HookOrigin?
  public var created: Int64
  public var updated: Int64

  public var id: String { review }

  public var reference: ChangeReference { ChangeReference(system: system, repository: repository, change: change) }

  public init(
    owner: String, review: String, reference: ChangeReference, settings: ReviewSettingsRecord, folder: String,
    at: Int64
  ) {
    self.owner = owner
    self.review = review
    self.system = reference.system
    self.repository = reference.repository
    self.change = reference.change
    self.revision = nil
    self.title = reference.label
    self.url = nil
    self.snapshot = nil
    self.folder = folder
    self.reviewers = settings.reviewers
    self.judge = settings.judge
    self.state = .requested
    self.sessions = []
    self.reports = []
    self.decision = nil
    self.publication = nil
    self.call = nil
    self.attempts = 0
    self.due = nil
    self.judgeRetries = 0
    self.waiting = nil
    self.failure = nil
    self.created = at
    self.updated = at
  }

  /// The review without its snapshot, as lists show it.
  public var summarized: CodeReviewRecord {
    var copy = self
    copy.snapshot = nil
    return copy
  }
}
