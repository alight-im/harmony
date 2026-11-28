// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// What `tcs apply` did, one line per resource (`+` created, `=` exists, `~` updated, `-`
/// pruned, `!` failed).
public struct HSRTCSApplyResult: Codable, Sendable, Equatable {
  /// Whether every resource applied.
  public var succeeded: Bool
  /// Its report, line by line.
  public var lines: [String]

  /// A ApplyResult from its parts.
  public init(succeeded: Bool, lines: [String]) {
    self.succeeded = succeeded
    self.lines = lines
  }
}
