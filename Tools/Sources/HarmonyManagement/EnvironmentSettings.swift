import Foundation

/// The variables harmonyd runs with, in `~/.harmony/server.env` format:
/// `KEY=value` lines, `#` comments, blank lines ignored, whitespace around
/// keys and values trimmed.
public struct EnvironmentSettings: Equatable, Sendable {
  /// The saved variables.
  public var values: [String: String]

  /// Creates settings from `values`.
  public init(values: [String: String] = [:]) {
    self.values = values
  }

  /// Parses env-file text; malformed lines are skipped.
  public init(parsing text: String) {
    var values: [String: String] = [:]
    for rawLine in text.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      guard !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
      let key = line[..<equals].trimmingCharacters(in: .whitespaces)
      guard !key.isEmpty else { continue }
      values[key] = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
    }
    self.values = values
  }

  /// The env-file text: one `KEY=value` line per variable, sorted by key.
  public var serialized: String {
    values.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
      + (values.isEmpty ? "" : "\n")
  }

  /// Whether `key` names a secret, whose value is masked when listed.
  public static func isSecret(_ key: String) -> Bool {
    ["TOKEN", "SECRET", "KEY", "PASSWORD"].contains { key.contains($0) }
  }

  /// `value` with all but its first and last two characters hidden;
  /// values of eight characters or fewer are hidden entirely.
  public static func masked(_ value: String) -> String {
    value.count <= 8 ? "****" : "\(value.prefix(2))…\(value.suffix(2))"
  }

  /// `value` as it should be shown for `key`.
  public static func display(_ value: String, for key: String) -> String {
    isSecret(key) ? masked(value) : value
  }

  /// Whether `key` can be written to an env file and read back.
  public static func isValidName(_ key: String) -> Bool {
    !key.isEmpty && !key.contains("=") && !key.contains(where: \.isWhitespace) && !key.hasPrefix("#")
  }
}
