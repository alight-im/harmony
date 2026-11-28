/// Holds what a librarian tool call handed over, for the code that asked the
/// model to make it.
actor ToolCallCapture<Value: Sendable> {
  /// The last value handed over; nil before the call.
  private(set) var value: Value?

  func set(_ value: Value) {
    self.value = value
  }
}
