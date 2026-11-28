/// One thing a reviewer found (docs/REVIEW.md, Harmony's model of a change).
public struct ReviewFinding: Codable, Sendable, Hashable {
  /// How much the finding matters.
  public enum Severity: String, Codable, Sendable, Hashable, CaseIterable {
    /// The change must not land as it is.
    case blocking
    /// Worth doing, but the change may land without it.
    case advice
  }

  /// The file; nil for the change as a whole.
  public var path: String?
  /// The line in the new file; nil for the whole file or the whole change.
  public var line: Int?
  public var severity: Severity
  /// What is wrong and how to fix it, in Markdown.
  public var text: String

  public init(path: String? = nil, line: Int? = nil, severity: Severity, text: String) {
    self.path = path
    self.line = line
    self.severity = severity
    self.text = text
  }

  /// `Sources/A.swift:12`, `Sources/A.swift` or `the change`.
  public var place: String {
    switch (path, line) {
    case let (path?, line?): "\(path):\(line)"
    case let (path?, nil): path
    case (nil, _): "the change"
    }
  }
}
