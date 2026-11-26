/// Names the fields in which two records of the same type differ.
enum RecordDifference {
  /// The labels of the top-level fields whose values differ between `stored` and `expected`.
  static func fields<Record>(_ stored: Record, _ expected: Record) -> [String] {
    zip(Mirror(reflecting: stored).children, Mirror(reflecting: expected).children).compactMap { left, right in
      String(describing: left.value) == String(describing: right.value) ? nil : left.label
    }
  }
}
