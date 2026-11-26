import Foundation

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

  static func parse(toolName: String, input: String?) -> EditDiff? {
    guard supports(toolName), let input else { return nil }
    let object = jsonObject(input)
    if toolName == "apply_patch" || toolName == "apply_patch_v4a" {
      return patch((object?["input"] as? String) ?? (object?["patch"] as? String) ?? input)
    }
    guard let object,
      let path = (object["path"] as? String) ?? (object["file_path"] as? String)
    else { return nil }
    var edits = object["edits"] as? [[String: Any]] ?? []
    if object["old_string"] != nil || object["old_str"] != nil {
      edits.insert(object, at: 0)
    }
    var file = File(path: path, operation: "String replacement")
    for (index, edit) in edits.enumerated() {
      guard let old = (edit["old_string"] as? String) ?? (edit["old_str"] as? String),
        let new = (edit["new_string"] as? String) ?? (edit["new_str"] as? String)
      else { continue }
      let all = edit["replace_all"] as? Bool == true
      file.lines.append(Line(kind: .hunk, text: "Replacement \(index + 1)\(all ? " · all matches" : "")"))
      file.lines += textLines(old).map { Line(kind: .deletion, text: $0) }
      file.lines += textLines(new).map { Line(kind: .addition, text: $0) }
    }
    return file.lines.isEmpty ? nil : EditDiff(files: [file])
  }

  /// `text` as a JSON object, or nil when it is not one. A patch tool's input
  /// is often the bare patch text, and a call still streaming in is cut off
  /// mid-JSON, so "not JSON" is the expected answer here, not a failure.
  private static func jsonObject(_ text: String) -> [String: Any]? {
    guard let data = text.data(using: .utf8) else { return nil }
    do {
      return try JSONSerialization.jsonObject(with: data) as? [String: Any]
    } catch {
      return nil
    }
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
