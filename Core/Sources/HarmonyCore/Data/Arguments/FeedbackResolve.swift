/// Arguments of `harmony-feedback-resolve`: the report and what resolved it.
public struct FeedbackResolve: Codable, Sendable, Equatable {
  public var report: String
  public var note: String
  public var at: Int64

  public init(report: String, note: String, at: Int64) {
    self.report = report
    self.note = note
    self.at = at
  }
}
