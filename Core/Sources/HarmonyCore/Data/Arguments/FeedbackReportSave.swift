/// The arguments of `harmony-feedback-send`: a report from the shake sheet
/// (docs/DATA.md, Feedback reports). The screenshot is uploaded first, as a
/// file, and named here by its file store key.
public struct FeedbackReportSave: Codable, Sendable, Equatable {
  public var report: String
  public var kind: FeedbackKind
  public var text: String
  public var screenshot: String?
  public var device: String
  public var system: String
  public var app: String
  public var screen: String
  public var conversation: String?
  public var diagnostics: String?
  /// When it was sent, in milliseconds since 1970.
  public var at: Int64

  public init(
    report: String, kind: FeedbackKind, text: String, screenshot: String?, device: String, system: String,
    app: String, screen: String, conversation: String?, diagnostics: String?, at: Int64
  ) {
    self.report = report
    self.kind = kind
    self.text = text
    self.screenshot = screenshot
    self.device = device
    self.system = system
    self.app = app
    self.screen = screen
    self.conversation = conversation
    self.diagnostics = diagnostics
    self.at = at
  }

  /// The longest `diagnostics` one report may carry.
  public static let maximumDiagnostics = 200_000
}
