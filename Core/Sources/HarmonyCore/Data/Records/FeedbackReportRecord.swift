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
  /// Further screenshot keys, after the legacy first screenshot.
  public var additionalScreenshots: [String]?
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
  /// How bad it is, set by people testing internal builds; nil from
  /// production.
  public var severity: FeedbackSeverity?
  /// When it was sent, in milliseconds since 1970.
  public var created: Int64

  public init(owner: String, save: FeedbackReportSave) {
    self.owner = owner
    report = save.report
    kind = save.kind
    text = save.text
    screenshot = save.screenshot
    additionalScreenshots = save.additionalScreenshots
    device = save.device
    system = save.system
    app = save.app
    screen = save.screen
    conversation = save.conversation
    severity = save.severity
    created = save.at
  }

  /// All screenshot keys in the order attached.
  public var allScreenshots: [String] {
    (screenshot.map { [$0] } ?? []) + (additionalScreenshots ?? [])
  }
}

/// How bad a reported problem is, from internal builds' severity slider.
public enum FeedbackSeverity: Int, Codable, Sendable, CaseIterable, Comparable {
  /// Cosmetic: worth fixing, nothing is in the way.
  case minor = 1
  /// Gets in the way, with a way around it.
  case moderate = 2
  /// Breaks something people rely on.
  case major = 3
  /// Blocks using the app, loses data or crashes: fix before anything else.
  case critical = 4

  public static func < (left: Self, right: Self) -> Bool { left.rawValue < right.rawValue }
}

/// What a feedback report is about.
public enum FeedbackKind: String, Codable, Sendable, CaseIterable {
  /// Something went wrong.
  case bug
  /// Something could be better.
  case idea
}
