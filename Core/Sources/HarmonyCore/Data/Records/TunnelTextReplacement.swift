/// A text edit requested as part of `patch_and_run_script`.
public struct TunnelTextReplacement: Codable, Sendable, Equatable {
  public var path: String
  public var find: String
  public var replace: String
  /// The exact number of matches required; defaults to one.
  public var expectedOccurrences: Int64?

  public init(path: String, find: String, replace: String, expectedOccurrences: Int64? = nil) {
    self.path = path
    self.find = find
    self.replace = replace
    self.expectedOccurrences = expectedOccurrences
  }
}
