@testable import HarmonyMigration

/// Writes V1 value literals and log lines the way the C++ core does (`kten_to_text`, `kten_log_line`).
enum LegacyText {
  /// A text value with V1's escapes.
  static func quote(_ text: String) -> String {
    var out = "\""
    for character in text {
      switch character {
      case "\"": out += "\\\""
      case "\\": out += "\\\\"
      case "\n": out += "\\n"
      case "\r": out += "\\r"
      case "\t": out += "\\t"
      default: out.append(character)
      }
    }
    return out + "\""
  }

  /// `Tag { a: 1, b: "x" }`.
  static func object(_ tag: String, _ fields: KeyValuePairs<String, String>) -> String {
    fields.isEmpty ? "\(tag) { }" : "\(tag) { " + fields.map { "\($0.key): \($0.value)" }.joined(separator: ", ") + " }"
  }

  /// `[a, b]`.
  static func list(_ items: [String]) -> String { "[" + items.joined(separator: ", ") + "]" }

  /// One log line: the checksum, a space, the value text and a newline.
  static func line(_ text: String) -> String {
    let checksum = String(LegacyCRC32.checksum(ArraySlice(Array(text.utf8))), radix: 16)
    return String(repeating: "0", count: 8 - checksum.count) + checksum + " " + text + "\n"
  }

  /// A `Setting` record.
  static func setting(_ key: String, _ value: String) -> String {
    line(object("Setting", ["key": quote(key), "value": value]))
  }

  /// A `Setting` record that removes the key.
  static func removal(_ key: String) -> String { line(object("Setting", ["key": quote(key)])) }

  /// A message record.
  static func message(
    _ id: String,
    parent: String = "",
    role: String,
    status: String = "Complete",
    model: String = "",
    created: Int,
    content: String = "",
    outputs: [String] = [],
    results: [String] = [],
    attachments: [String] = []
  ) -> String {
    line(
      object(
        "Message",
        [
          "id": quote(id), "parent": quote(parent), "model": quote(model), "created": "\(created)",
          "status": ".\(status)", "role": ".\(role)", "content": quote(content),
          "outputs": list(outputs), "results": list(results), "attachments": list(attachments),
        ]))
  }

  static func textOutput(_ text: String, phase: String? = nil) -> String {
    phase.map { object("Text", ["text": quote(text), "phase": quote($0)]) } ?? object("Text", ["text": quote(text)])
  }

  static func reasonOutput(_ text: String, signature: String, origin: String? = nil, full: Bool = false) -> String {
    var fields: KeyValuePairs<String, String> = ["text": quote(text), "signature": quote(signature), "full_reasoning": "\(full)"]
    if let origin { fields = ["text": quote(text), "signature": quote(signature), "full_reasoning": "\(full)", "origin": quote(origin)] }
    return object("Reason", fields)
  }

  static func callOutput(_ id: String, name: String, input: String) -> String {
    object("Call", ["id": quote(id), "name": quote(name), "input": quote(input)])
  }

  static func result(_ callID: String, name: String, output: String = "", error: String = "", failed: Bool = false) -> String {
    object("Result", ["call_id": quote(callID), "name": quote(name), "output": quote(output), "error": quote(error), "failed": "\(failed)"])
  }

  static func attachment(_ id: String, filename: String, mime: String, size: Int) -> String {
    object("Attachment", ["id": quote(id), "filename": quote(filename), "mime": quote(mime), "size": "\(size)"])
  }
}
