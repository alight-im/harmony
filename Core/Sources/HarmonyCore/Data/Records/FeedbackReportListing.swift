/// One feedback report as `harmony-feedback-reports` answers it: the report
/// and, once resolved, its resolution.
public struct FeedbackReportListing: Codable, Sendable, Equatable {
  public var report: FeedbackReportRecord
  public var resolution: FeedbackResolutionRecord?

  public init(report: FeedbackReportRecord, resolution: FeedbackResolutionRecord?) {
    self.report = report
    self.resolution = resolution
  }
}
