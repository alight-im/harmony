import Foundation

extension Date {
  /// The date `milliseconds` after 1970, the way the data model stores times.
  init(milliseconds: Int64) {
    self.init(timeIntervalSince1970: Double(milliseconds) / 1000)
  }
}
