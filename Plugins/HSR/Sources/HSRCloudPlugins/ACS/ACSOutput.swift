import Foundation
import HarmonyHSR

/// Reads what the `acs` CLI prints.
enum ACSOutput {
  /// The body of a `acs call` answer: `status <code>` on the first line,
  /// then the body (pretty JSON, or the text itself), or `(empty)`.
  static func callBody(_ output: String, command: String) throws -> String {
    let lines = output.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
    guard let first = lines.first, first.hasPrefix("status ") else {
      throw CloudCommandError.unexpectedOutput(tool: HSRACSCommandLine.executable, command: command, reason: "no status line in \"\(output.prefix(200))\"")
    }
    let body = lines.count > 1 ? String(lines[1]) : ""
    return body.trimmingCharacters(in: .whitespacesAndNewlines) == "(empty)" ? "" : body
  }

  /// `text`, JSON, decoded as `type`.
  static func decode<Value: Decodable>(_ type: Value.Type, from text: String, command: String) throws -> Value {
    do {
      return try JSONDecoder().decode(type, from: Data(text.utf8))
    } catch {
      throw CloudCommandError.unexpectedOutput(tool: HSRACSCommandLine.executable, command: command, reason: "it is not a \(Value.self): \(error)")
    }
  }

  /// The `items` of a list answer (`{"items": [...], "total": …}`).
  static func items<Item: Decodable>(_ type: Item.Type, from text: String, command: String) throws -> [Item] {
    try decode(ACSList<Item>.self, from: text, command: command).items
  }

  /// The lines of a text answer, without the newline `acs` ends it with.
  static func lines(_ text: String) -> [String] {
    let trimmed = text.hasSuffix("\n") ? String(text.dropLast()) : text
    return trimmed.isEmpty ? [] : trimmed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }
}

/// A control-plane list: `{"items": [...], "total": …, "nextOffset": …}`.
struct ACSList<Item: Decodable>: Decodable {
  var items: [Item]
}
