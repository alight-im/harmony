/// The arguments of `harmony-feedback-reports`: which of the caller's
/// reports, newest first (docs/DATA.md, Feedback reports). Every field is
/// optional; none answers every report.
public struct FeedbackReportsQuery: Codable, Sendable, Equatable {
  /// Only this report.
  public var report: String?
  /// At most this many, the newest first.
  public var latest: Int?
  /// The page after this report: only reports older than it.
  public var before: String?
  /// Only reports not yet resolved.
  public var unresolved: Bool?

  public init(report: String? = nil, latest: Int? = nil, before: String? = nil, unresolved: Bool? = nil) {
    self.report = report
    self.latest = latest
    self.before = before
    self.unresolved = unresolved
  }
}
