/// One row of the `feedback_reports` table: what a person reported from an
/// app by shaking the device (docs/DATA.md, Feedback reports).
///
/// Server-only: no query reads it, so it never syncs back to a device. The
/// server also writes a line for each to its own log, for the people who
/// read the reports.
public struct FeedbackReportRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// The report's id, made by the app.
  public var report: String
  public var kind: FeedbackKind
  /// What the person wrote.
  public var text: String
  /// The screenshot's file store key, unless the person left it out.
  public var screenshot: String?
  /// The device's model, such as `iPhone18,1`.
  public var device: String
  /// The operating system and its version, such as `iOS 27.0`.
  public var system: String
  /// The app's version and build.
  public var app: String
  /// The screen the person was on.
  public var screen: String
  /// The conversation on screen, if any.
  public var conversation: String?
  /// A debug build's details for developers, as `key=value` lines: the
  /// replica's state, the route, the latest log lines. Nil from production.
  public var diagnostics: String?
  /// When it was sent, in milliseconds since 1970.
  public var created: Int64

  public init(owner: String, save: FeedbackReportSave) {
    self.owner = owner
    report = save.report
    kind = save.kind
    text = save.text
    screenshot = save.screenshot
    device = save.device
    system = save.system
    app = save.app
    screen = save.screen
    conversation = save.conversation
    diagnostics = save.diagnostics
    created = save.at
  }
}

/// What a feedback report is about.
public enum FeedbackKind: String, Codable, Sendable, CaseIterable {
  /// Something went wrong.
  case bug
  /// Something could be better.
  case idea
}
