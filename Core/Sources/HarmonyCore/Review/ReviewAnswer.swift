/// One review as a model wrote it in the review XML form (docs/REVIEW.md,
/// The review XML form), before Harmony applies the decision's rules.
public struct ReviewAnswer: Codable, Sendable, Hashable {
  public var verdict: ReviewVerdict
  public var summary: String
  public var findings: [ReviewFinding]

  public init(verdict: ReviewVerdict, summary: String, findings: [ReviewFinding]) {
    self.verdict = verdict
    self.summary = summary
    self.findings = findings
  }
}
