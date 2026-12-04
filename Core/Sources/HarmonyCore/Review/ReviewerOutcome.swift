/// How one model's part in a review ended, as the change shows it
/// (docs/LINKED_APPS.md, Code review). A reviewer that did not review is
/// never left out: silence would read as "no findings".
public struct ReviewerOutcome: Codable, Sendable, Hashable {
  public enum State: String, Codable, Sendable, Hashable {
    /// It wrote a review.
    case reviewed
    /// It answered, but with no review in its answer: most often a refusal.
    case noReview = "no-review"
    /// Its provider refused it for usage: a limit, a quota or a rate.
    case outOfUsage = "out-of-usage"
    /// It failed for another reason.
    case failed
  }

  public var role: ReviewSession.Role
  /// The reviewer's number, from 1; 0 for the final reviewer.
  public var number: Int
  /// `provider/model`.
  public var model: String
  public var state: State
  /// Why it did not review, in its own words where it gave any.
  public var reason: String?
  /// How many findings it reported; nil when it did not review.
  public var findings: Int?

  public init(role: ReviewSession.Role, number: Int, model: String, state: State, reason: String? = nil, findings: Int? = nil) {
    self.role = role
    self.number = number
    self.model = model
    self.state = state
    self.reason = reason
    self.findings = findings
  }

  /// What a first reviewer's report says of it.
  public init(_ report: ReviewerReport) {
    let session = report.session
    let model = "\(session.model.provider)/\(session.model.model)"
    if let answer = report.answer {
      self.init(role: session.role, number: session.number, model: model, state: .reviewed, findings: answer.findings.count)
    } else {
      let reason = report.missing ?? "It did not answer."
      self.init(role: session.role, number: session.number, model: model, state: Self.state(of: reason), reason: reason)
    }
  }

  /// The final reviewer's, when its review ended the way `failure` says.
  public init(final session: ReviewSession, failure: String?, findings: Int?) {
    let model = "\(session.model.provider)/\(session.model.model)"
    if let failure {
      self.init(role: session.role, number: session.number, model: model, state: Self.state(of: failure), reason: failure)
    } else {
      self.init(role: session.role, number: session.number, model: model, state: .reviewed, findings: findings)
    }
  }

  /// Reads the state out of a failure's own text.
  static func state(of reason: String) -> State {
    let text = reason.lowercased()
    if text.contains("could not be read") { return .noReview }
    for mark in ["usage limit", "rate limit", "rate-limit", "quota", "429", "out of usage", "credit"] where text.contains(mark) {
      return .outOfUsage
    }
    return .failed
  }
}

extension CodeReviewRecord {
  /// Every model's outcome so far: the first reviewers', then the final
  /// reviewer's once it has one.
  public var outcomes: [ReviewerOutcome] {
    var outcomes = reports.sorted { $0.session.number < $1.session.number }.map(ReviewerOutcome.init)
    guard let judge = sessions.first(where: { $0.role == .judge }) else { return outcomes }
    if decision != nil {
      outcomes.append(ReviewerOutcome(final: judge, failure: nil, findings: decision?.findings.count))
    } else if state == .failed, let failure {
      outcomes.append(ReviewerOutcome(final: judge, failure: failure, findings: nil))
    }
    return outcomes
  }
}
