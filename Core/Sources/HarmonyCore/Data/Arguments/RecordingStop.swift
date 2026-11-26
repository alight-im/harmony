/// The arguments of `harmony-recording-stop`: when the session ends.
public struct RecordingStop: Codable, Sendable, Equatable {
  /// When the session ends, in milliseconds since 1970.
  public var at: Int64

  public init(at: Int64) {
    self.at = at
  }
}
