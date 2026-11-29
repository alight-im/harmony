/// A row of `feedback_resolutions`: one of the owner's feedback reports
/// marked resolved, with what was done (docs/DATA.md, Feedback reports).
public struct FeedbackResolutionRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// The resolved report's id, as in `feedback_reports`.
  public var report: String
  /// What fixed it, or why it needs nothing.
  public var note: String
  /// When it was marked resolved, in milliseconds since 1970.
  public var resolved: Int64

  public init(owner: String, report: String, note: String, resolved: Int64) {
    self.owner = owner
    self.report = report
    self.note = note
    self.resolved = resolved
  }
}
