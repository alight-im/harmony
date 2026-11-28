/// The judged result of a review, after Harmony applied the decision's rules
/// (docs/REVIEW.md, Harmony's model of a change).
public struct ReviewDecision: Codable, Sendable, Hashable {
  public var verdict: ReviewVerdict
  public var summary: String
  public var findings: [ReviewFinding]
  /// Every changed file no blocking finding names, in the change's order.
  public var reviewedFiles: [String]

  public init(verdict: ReviewVerdict, summary: String, findings: [ReviewFinding], reviewedFiles: [String]) {
    self.verdict = verdict
    self.summary = summary
    self.findings = findings
    self.reviewedFiles = reviewedFiles
  }

  /// The decision the final review's `answer` makes on `snapshot`:
  ///
  /// - a finding on a path the change does not touch moves to the change as
  ///   a whole, its text prefixed with the path it named;
  /// - a line past the patched end of its file, or on a deleted file, is
  ///   dropped, so the finding names the whole file;
  /// - the verdict is `requestChanges` exactly when a blocking finding is
  ///   kept, whatever the answer said;
  /// - every changed file without a blocking finding is reviewed, and a
  ///   blocking finding on the change as a whole leaves none reviewed.
  public init(judging answer: ReviewAnswer, on snapshot: ChangeSnapshot) {
    let findings = answer.findings.map { finding -> ReviewFinding in
      var placed = finding
      guard let path = finding.path else { return placed }
      guard let file = snapshot.file(at: path) else {
        placed.path = nil
        placed.line = nil
        placed.text = "`\(path)`\(finding.line.map { ":\($0)" } ?? ""): \(finding.text)"
        return placed
      }
      if let line = finding.line, file.status == .deleted || line > (file.lastPatchedLine ?? Int.max) {
        placed.line = nil
      }
      return placed
    }
    let blocking = findings.filter { $0.severity == .blocking }
    let blockedPaths = Set(blocking.compactMap(\.path))
    let wholeChangeBlocked = blocking.contains { $0.path == nil }
    self.verdict = blocking.isEmpty ? .approve : .requestChanges
    self.summary = answer.summary
    self.findings = findings
    self.reviewedFiles = wholeChangeBlocked ? [] : snapshot.files.map(\.path).filter { !blockedPaths.contains($0) }
  }
}
