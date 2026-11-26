/// Checks the names App plugins pass to host tools (targets, triples,
/// products, changeset ids): letters, digits, `-`, `.` and `_` only, so a
/// name can never become an option or a path.
public enum HSRToolName {
  /// `value` when it is a plain name.
  public static func checked(_ value: String) throws -> String {
    guard !value.isEmpty, !value.hasPrefix("-"), value.utf8.allSatisfy({
      ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 46 || $0 == 95
    }) else { throw HSRToolError.invalidName(value) }
    return value
  }

  /// `debug` (the default) or `release`.
  public static func configuration(_ value: String?) throws -> String {
    let value = value ?? "debug"
    guard value == "debug" || value == "release" else { throw HSRToolError.invalidConfiguration(value) }
    return value
  }
}

/// Why an App plugin refused a host tool call.
public enum HSRToolError: Error, Equatable, Sendable, CustomStringConvertible {
  case unsupported(app: String, operation: String)
  case invalidName(String)
  case invalidConfiguration(String)
  case missingTitle
  case missingArgument(String)
  case pathOutsideWork(String)

  public var description: String {
    switch self {
    case .unsupported(let app, let operation): "\(app) does not support the operation \(operation)."
    case .invalidName(let value): "The name is invalid: \(value)."
    case .invalidConfiguration(let value): "The build configuration is invalid: \(value)."
    case .missingTitle: "A Cairn changeset title is required."
    case .missingArgument(let name): "The call needs \(name)."
    case .pathOutsideWork(let path): "\(path) is outside the Work folder."
    }
  }
}
