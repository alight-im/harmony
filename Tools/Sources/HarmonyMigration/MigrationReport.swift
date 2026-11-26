/// Collects what a migration run counted and every issue it met.
public actor MigrationReport {
  private var counts: [String: Int] = [:]
  private var found: [MigrationIssue] = []

  public init() {}

  /// Adds `amount` to the count named `name`.
  func count(_ name: String, by amount: Int = 1) {
    counts[name, default: 0] += amount
  }

  /// Records an issue.
  func issue(_ severity: MigrationIssue.Severity, _ location: String, _ detail: String) {
    found.append(MigrationIssue(severity: severity, location: location, detail: detail))
  }

  /// Records a mismatch found by verification. Only the first `mismatchDetailLimit` get their own
  /// line; all are counted.
  func mismatch(_ location: String, _ detail: String) {
    counts["mismatches", default: 0] += 1
    if counts["mismatches", default: 0] <= Self.mismatchDetailLimit { issue(.mismatch, location, detail) }
  }

  private static let mismatchDetailLimit = 1000

  /// The counts and issues so far.
  public func summary() -> MigrationSummary {
    MigrationSummary(counts: counts, issues: found)
  }
}

/// The result of a migration run: how many of each thing, and every issue.
public struct MigrationSummary: Sendable, Equatable {
  /// Counts by name, such as `conversations` or `skipped.damaged-lines`.
  public var counts: [String: Int]
  public var issues: [MigrationIssue]

  public init(counts: [String: Int], issues: [MigrationIssue]) {
    self.counts = counts
    self.issues = issues
  }

  /// True when nothing was skipped and nothing mismatched; warnings alone do not fail a run.
  public var isClean: Bool { !issues.contains { $0.severity != .warning } }

  /// True when verification found something missing or different.
  public var hasMismatch: Bool { issues.contains { $0.severity == .mismatch } || counts["mismatches", default: 0] > 0 }

  /// The summary as text for a terminal or the report file: counts, then one line per issue.
  public var text: String {
    var lines = ["Counts:"]
    for (name, value) in counts.sorted(by: { $0.key < $1.key }) { lines.append("  \(name): \(value)") }
    let severities: [MigrationIssue.Severity] = [.mismatch, .skipped, .warning]
    lines.append("Issues: " + severities.map { severity in "\(issues.filter { $0.severity == severity }.count) \(severity.rawValue)" }.joined(separator: ", "))
    for issue in issues { lines.append("  \(issue)") }
    return lines.joined(separator: "\n")
  }
}
