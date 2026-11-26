/// What reading one line of a V1 log gave.
enum LegacyLogEvent: Sendable, Equatable {
  /// A whole record. `lossy` is true when invalid UTF-8 in its text was replaced.
  case record(LegacyValue, line: Int, lossy: Bool)
  /// A line V1 skips: a bad prefix, a checksum that does not match, or text that does not parse.
  case damaged(line: Int, reason: String)
  /// Bytes after the last newline: a write that never finished. V1 ignores them.
  case tornTail(line: Int, bytes: Int)
}
