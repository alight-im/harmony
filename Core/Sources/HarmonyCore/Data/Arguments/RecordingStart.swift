/// The arguments of `harmony-recording-start`: the session to record under
/// and when it begins.
public struct RecordingStart: Codable, Sendable, Equatable {
  /// The session's id, naming the export directory; the caller makes it, so
  /// a start it can answer is the session it asked for.
  public var session: String
  /// When the session begins, in milliseconds since 1970.
  public var at: Int64

  public init(session: String, at: Int64) {
    self.session = session
    self.at = at
  }
}
