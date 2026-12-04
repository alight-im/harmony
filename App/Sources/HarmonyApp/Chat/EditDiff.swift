import Foundation
import HarmonyCore

/// The changes requested by one edit tool, kept with its original call.
/// Replacement fragments have no source line numbers; V4A supplies context,
/// rather than numeric unified-diff ranges.
struct EditDiff: Hashable {
  struct Line: Hashable {
    enum Kind: Hashable { case context, addition, deletion, hunk }
    var kind: Kind
    var text: String
  }

  struct File: Hashable {
    var path: String
    var destination: String?
    var operation: String
    var lines: [Line] = []
    var additions: Int { lines.filter { $0.kind == .addition }.count }
    var deletions: Int { lines.filter { $0.kind == .deletion }.count }
  }

  var files: [File]
  var additions: Int { files.reduce(0) { $0 + $1.additions } }
  var deletions: Int { files.reduce(0) { $0 + $1.deletions } }

  static func supports(_ name: String) -> Bool {
    ["edit_file", "str_replace", "str_replace_editor", "apply_patch", "apply_patch_v4a"].contains(name)
  }

  /// The changes `call` requests; nil when it is not an edit tool or its
  /// arguments name no change.
  ///
  /// The arguments come from the call's typed ``MessagePart/fields``. A patch
  /// tool's patch is its `input` or `patch` argument, else the call's input
  /// text, which for a bare patch is the patch itself. A string replacement
  /// needs `path` (or `file_path`), `old_string` (or `old_str`) and
  /// `new_string` (or `new_str`); a call stored before fields were kept has
  /// none, so it shows no diff.
  static func parse(_ call: MessagePart) -> EditDiff? {
    guard supports(call.tool) else { return nil }
    if call.tool == "apply_patch" || call.tool == "apply_patch_v4a" {
      return patch(call.field("input", "patch") ?? call.input)
    }
    guard let path = call.field("path", "file_path"),
      let old = call.field("old_string", "old_str"),
      let new = call.field("new_string", "new_str")
    else { return nil }
    // ToolCallText writes a true argument as "yes".
    let all = call.field("replace_all") == "yes"
    var file = File(path: path, operation: "String replacement")
    file.lines.append(Line(kind: .hunk, text: "Replacement 1\(all ? " · all matches" : "")"))
    file.lines += textLines(old).map { Line(kind: .deletion, text: $0) }
    file.lines += textLines(new).map { Line(kind: .addition, text: $0) }
    return EditDiff(files: [file])
  }

  private static func textLines(_ text: String) -> [String] {
    guard !text.isEmpty else { return [] }
    var lines = text.components(separatedBy: "\n")
    if lines.last == "" { lines.removeLast() }
    return lines
  }

  private static func patch(_ text: String) -> EditDiff? {
    var files: [File] = []
    for raw in text.components(separatedBy: "\n") {
      let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
      let headers = [("*** Update File: ", "Modified"), ("*** Add File: ", "Added"), ("*** Delete File: ", "Deleted")]
      if let header = headers.first(where: { line.hasPrefix($0.0) }) {
        files.append(File(path: String(line.dropFirst(header.0.count)), operation: header.1))
        continue
      }
      guard !files.isEmpty else { continue }
      let index = files.count - 1
      if line.hasPrefix("*** Move to: ") {
        files[index].destination = String(line.dropFirst("*** Move to: ".count))
        files[index].operation = "Renamed"
      } else if line.hasPrefix("@@") {
        files[index].lines.append(Line(kind: .hunk, text: line))
      } else if line.hasPrefix("+") {
        files[index].lines.append(Line(kind: .addition, text: String(line.dropFirst())))
      } else if line.hasPrefix("-") {
        files[index].lines.append(Line(kind: .deletion, text: String(line.dropFirst())))
      } else if line.hasPrefix(" ") {
        files[index].lines.append(Line(kind: .context, text: String(line.dropFirst())))
      }
    }
    return files.isEmpty ? nil : EditDiff(files: files)
  }
}
