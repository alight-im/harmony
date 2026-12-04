// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// The SDK’s declarative apply report, one line per resource (`+` created, `=` exists, `~` updated, `-`
/// pruned, `!` failed).
public struct HSRACSApplyResult: Codable, Sendable, Equatable {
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
