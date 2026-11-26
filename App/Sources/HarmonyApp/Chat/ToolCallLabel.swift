import Foundation
import HarmonyCore

/// How a tool call reads in the activity list and detail view.
extension MessagePart {
  /// The tool's name as words: "read_file" becomes "Read File".
  var toolLabel: String {
    tool.replacingOccurrences(of: "_", with: " ")
      .split(separator: " ")
      .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
      .joined(separator: " ")
  }

  /// What the model said the call does, else the first line of its input,
  /// else the tool's label.
  var summary: String {
    if let purpose { return purpose }
    let line = input.split(separator: "\n").first.map(String.init) ?? ""
    return line.isEmpty ? toolLabel : line
  }

  /// The verb for the tool.
  var verb: ToolCallVerb { ToolCallVerb(toolName: tool) }
}
