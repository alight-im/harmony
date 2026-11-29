import KwiftDB

extension FeedbackReportRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = FeedbackReportRecord
    public var owner: String
    public var report: String
    public init(owner: String, report: String) { self.owner = owner; self.report = report }
    public var values: [Value] { [.text(owner), .text(report)] }
  }
  public static var table: HarmonyTable { .feedbackReports }
  public var key: Key { Key(owner: owner, report: report) }
}

extension FeedbackResolutionRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = FeedbackResolutionRecord
    public var owner: String
    public var report: String
    public init(owner: String, report: String) { self.owner = owner; self.report = report }
    public var values: [Value] { [.text(owner), .text(report)] }
  }
  public static var table: HarmonyTable { .feedbackResolutions }
  public var key: Key { Key(owner: owner, report: report) }
}
