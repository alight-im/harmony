/// A review's decision, after Harmony applied its rules: what an adapter
/// writes back (docs/REVIEW.md, Harmony's model of a change).
public struct HSRReviewDecision: Codable, Sendable, Hashable {
  public enum Verdict: String, Codable, Sendable, Hashable {
    case approve
    case requestChanges
  }

  public var verdict: Verdict
  public var summary: String
  public var findings: [HSRReviewFinding]
  /// Every changed file no blocking finding names: the files to mark reviewed.
  public var reviewedFiles: [String]

  public init(verdict: Verdict, summary: String, findings: [HSRReviewFinding], reviewedFiles: [String]) {
    self.verdict = verdict
    self.summary = summary
    self.findings = findings
    self.reviewedFiles = reviewedFiles
  }
}
