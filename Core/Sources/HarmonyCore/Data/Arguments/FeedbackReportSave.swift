/// The arguments of `harmony-feedback-send`: a report from the shake sheet
/// (docs/DATA.md, Feedback reports). The screenshot is uploaded first, as a
/// files, and named here by their file store keys.
public struct FeedbackReportSave: Codable, Sendable, Equatable {
  public var report: String
  public var kind: FeedbackKind
  public var text: String
  public var screenshot: String?
  /// Further screenshots, after `screenshot`, for compatibility with older clients.
  public var additionalScreenshots: [String]?
  public var device: String
  public var system: String
  public var app: String
  public var screen: String
  public var conversation: String?
  public var severity: FeedbackSeverity?
  /// When it was sent, in milliseconds since 1970.
  public var at: Int64

  public init(
    report: String, kind: FeedbackKind, text: String, screenshot: String?, device: String, system: String,
    app: String, screen: String, conversation: String?, severity: FeedbackSeverity?, at: Int64,
    additionalScreenshots: [String]? = nil
  ) {
    self.report = report
    self.kind = kind
    self.text = text
    self.screenshot = screenshot
    self.additionalScreenshots = additionalScreenshots
    self.device = device
    self.system = system
    self.app = app
    self.screen = screen
    self.conversation = conversation
    self.severity = severity
    self.at = at
  }

  /// All screenshot keys in the order attached.
  public var allScreenshots: [String] {
    (screenshot.map { [$0] } ?? []) + (additionalScreenshots ?? [])
  }
}
