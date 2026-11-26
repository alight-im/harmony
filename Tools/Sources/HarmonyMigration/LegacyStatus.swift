/// A V1 message status.
enum LegacyStatus: Sendable, Equatable {
  case complete, streaming, stopped, failed

  /// The status named by a record's `status` variant; V1 reads anything else as `Complete`.
  init(_ value: LegacyValue?) {
    switch value?.tag {
    case "Streaming": self = .streaming
    case "Stopped": self = .stopped
    case "Failed": self = .failed
    default: self = .complete
    }
  }
}
