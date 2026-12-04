import ACSResponses
#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Checks the values cloud plugins put into CLI argument arrays. The
/// arrays never pass through a shell, so the dangers are a value read as an
/// option (a leading `-`), a path that leaves the Work folder, and control
/// characters.
enum CloudArgument {
  /// `value`, when it is non-empty, starts with no `-` and holds no control character.
  static func plain(_ value: String?, _ name: String) throws -> String {
    guard let value, !value.isEmpty else { throw CloudCommandError.missingArgument(name) }
    guard !value.hasPrefix("-") else {
      throw CloudCommandError.invalidArgument(name: name, value: value, reason: "it must not start with -")
    }
    guard !value.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
      throw CloudCommandError.invalidArgument(name: name, value: value, reason: "it holds a control character")
    }
    return value
  }

  /// `value`, when it is a plain name: letters, digits, `-`, `_`, `.` and
  /// `:` (ids, regions, profiles), not starting with `-`.
  static func name(_ value: String?, _ name: String) throws -> String {
    let value = try plain(value, name)
    guard value.unicodeScalars.allSatisfy({ isASCIIAlphanumeric($0) || "-_.:".unicodeScalars.contains($0) })
    else {
      throw CloudCommandError.invalidArgument(
        name: name, value: value, reason: "only letters, digits, -, _, . and : are allowed")
    }
    return value
  }

  /// `value`, when it is a relative path inside the Work folder: no leading
  /// `/` or `~`, no `..` component.
  static func workPath(_ value: String?, _ name: String) throws -> String {
    let value = try plain(value, name)
    guard !value.hasPrefix("/"), !value.hasPrefix("~"), !value.unicodeScalars.contains("\\"),
      !value.split(separator: "/").contains("..")
    else { throw CloudCommandError.invalidArgument(name: name, value: value, reason: "it is outside the Work folder") }
    return value
  }

  /// `value`, when it is a path segment list for a URL path: no `..`, `?`
  /// or `#`, no leading `/`.
  static func urlPath(_ value: String?, _ name: String, allowEmpty: Bool = false) throws -> String {
    if allowEmpty, value?.isEmpty ?? true { return "" }
    let value = try plain(value, name)
    guard !value.hasPrefix("/"), !value.unicodeScalars.contains("?"),
      !value.unicodeScalars.contains("#"), !value.unicodeScalars.contains(" "),
      !value.split(separator: "/").contains("..")
    else { throw CloudCommandError.invalidArgument(name: name, value: value, reason: "it is not a plain relative path") }
    return value
  }

  /// `value` percent-encoded for a query string.
  static func query(_ value: String) -> String {
    // Every byte but the unreserved ones, so non-ASCII letters too.
    value.utf8.map { byte in
      let scalar = Unicode.Scalar(byte)
      if isASCIIAlphanumeric(scalar) || "-._~".unicodeScalars.contains(scalar) { return String(Character(scalar)) }
      return (byte < 16 ? "%0" : "%") + String(byte, radix: 16, uppercase: true)
    }.joined()
  }

  private static func isASCIIAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar {
    case "a"..."z", "A"..."Z", "0"..."9": true
    default: false
    }
  }
}
