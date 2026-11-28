import HarmonyHSR

/// The words adapters write for a decision, the same in every system.
enum ReviewDecisionText {
  /// `Harmony review 1a2b3c4d`: the line every write starts with.
  static func signature(_ review: String) -> String { "Harmony review \(review.prefix(8))" }

  /// A finding as a comment on its line or file.
  static func finding(_ finding: HSRReviewFinding, review: String) -> String {
    "\(signature(review)) · \(finding.severity == .blocking ? "blocking" : "advice")\n\n\(finding.text)"
  }

  /// The decision as one comment on the whole change: the verdict, the
  /// summary, the findings that have no line comment, and the sessions.
  static func decision(_ publishing: HSRReviewPublishing, inlined: Set<Int>) -> String {
    let decision = publishing.decision
    var lines = [
      "\(signature(publishing.review)): " + (decision.verdict == .approve ? "approved" : "changes requested"),
      "", decision.summary,
    ]
    let rest = decision.findings.enumerated().filter { !inlined.contains($0.offset) }.map(\.element)
    if !rest.isEmpty {
      lines += ["", "Findings:"]
      for finding in rest {
        let place = finding.path.map { path in finding.line.map { "`\(path):\($0)`" } ?? "`\(path)`" } ?? "the change"
        lines.append("- \(place) (\(finding.severity.rawValue)): \(finding.text)")
      }
    }
    if !publishing.sessions.isEmpty {
      lines += ["", "Review sessions in Harmony Work: " + publishing.sessions.joined(separator: "; ")]
    }
    return lines.joined(separator: "\n")
  }
}
