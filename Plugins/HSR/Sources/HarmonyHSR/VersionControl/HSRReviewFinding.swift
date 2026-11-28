/// One thing a review found: Harmony's `ReviewFinding` on the plugin side.
public struct HSRReviewFinding: Codable, Sendable, Hashable {
  public enum Severity: String, Codable, Sendable, Hashable {
    case blocking
    case advice
  }

  /// The file; nil for the change as a whole.
  public var path: String?
  /// The line in the new file; nil for a whole file or the whole change.
  public var line: Int?
  public var severity: Severity
  /// Markdown.
  public var text: String

  public init(path: String? = nil, line: Int? = nil, severity: Severity, text: String) {
    self.path = path
    self.line = line
    self.severity = severity
    self.text = text
  }
}
