/// Something the migration did not carry over as is, or found wrong.
public struct MigrationIssue: Sendable, Equatable, CustomStringConvertible {
  /// How serious it is.
  public enum Severity: String, Sendable {
    /// A source record was dropped: damaged, or with nowhere to go.
    case skipped
    /// A record was carried over with something changed or left out.
    case warning
    /// Verification found the V2 side different from the source.
    case mismatch
  }

  public var severity: Severity
  /// Where: the file, store or record, such as `user_2abc/conversations/1f3c….kten:12`.
  public var location: String
  public var detail: String

  public init(severity: Severity, location: String, detail: String) {
    self.severity = severity
    self.location = location
    self.detail = detail
  }

  public var description: String { "\(severity.rawValue): \(location): \(detail)" }
}
