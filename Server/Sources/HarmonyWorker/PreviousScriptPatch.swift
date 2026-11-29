import Foundation

/// Applies `patch_and_run_script`'s edits to the previous script's source.
enum PreviousScriptPatch {
  enum Failure: Error, Equatable, CustomStringConvertible {
    case noEdits
    case emptyFind(Int)
    case occurrences(edit: Int, expected: Int64, found: Int)

    var description: String {
      switch self {
      case .noEdits:
        "Give at least one edit; to run a new script, use `run_script`."
      case .emptyFind(let edit):
        "Edit \(edit + 1) has an empty `find`."
      case .occurrences(let edit, let expected, let found):
        "Edit \(edit + 1) expected \(expected) occurrence(s) in the previous script, found \(found). Nothing ran."
      }
    }
  }

  /// `script` with every edit applied in order; each must match exactly as
  /// often as it expects (once by default), checked before it applies.
  static func apply(_ edits: [TunnelPatchAndRunInput.Edit], to script: String) throws(Failure) -> String {
    guard !edits.isEmpty else { throw .noEdits }
    var patched = script
    for (index, edit) in edits.enumerated() {
      guard !edit.find.isEmpty else { throw .emptyFind(index) }
      let found = patched.components(separatedBy: edit.find).count - 1
      let expected = edit.expectedOccurrences ?? 1
      guard Int64(found) == expected else { throw .occurrences(edit: index, expected: expected, found: found) }
      patched = patched.replacingOccurrences(of: edit.find, with: edit.replace)
    }
    return patched
  }
}
