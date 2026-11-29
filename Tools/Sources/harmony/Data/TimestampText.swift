import Foundation

/// Milliseconds since 1970, as the data stores them, read as a moment.
extension Int64 {
  /// The moment as ISO 8601 text in UTC.
  var timestampText: String {
    Date(timeIntervalSince1970: Double(self) / 1000).formatted(.iso8601)
  }
}
