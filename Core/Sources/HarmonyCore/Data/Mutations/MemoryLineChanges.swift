import Foundation

/// What a hand edit changed in a memory document, line by line, for the
/// `memory_history.changes` of the edit (docs/DATA.md, Memory).
enum MemoryLineChanges {
  /// The lines `new` removes from `old` and the lines it adds, one
  /// `Removed: …` or `Added: …` line each, removals first; nil when no
  /// nonblank line differs.
  static func between(_ old: String, _ new: String) -> String? {
    let before = lines(old)
    let after = lines(new)
    var removed: [String] = []
    var added: [String] = []
    for change in after.difference(from: before) {
      switch change {
      case .remove(_, let line, _): removed.append("Removed: \(line)")
      case .insert(_, let line, _): added.append("Added: \(line)")
      }
    }
    let all = removed + added
    return all.isEmpty ? nil : all.joined(separator: "\n")
  }

  private static func lines(_ text: String) -> [String] {
    text.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }
}
