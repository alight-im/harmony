/// One row of the `recordings` table: the account's context export session
/// (docs/DATA.md, Context export).
///
/// The row exists once the account has recorded at least once. While
/// `started` is set, every model request one of the account's replies makes
/// is written out as Markdown on the server.
public struct RecordingRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// When the current session began, in milliseconds since 1970; 0 when the
  /// account is not recording.
  public var started: Int64
  /// The current or last session's id, naming its export directory; nil
  /// before the first session.
  public var session: String?
  /// When the row last changed, in milliseconds since 1970.
  public var updated: Int64

  public init(owner: String, started: Int64, session: String?, updated: Int64) {
    self.owner = owner
    self.started = started
    self.session = session
    self.updated = updated
  }

  /// Whether the account is recording now.
  public var recording: Bool { started != 0 }
}
