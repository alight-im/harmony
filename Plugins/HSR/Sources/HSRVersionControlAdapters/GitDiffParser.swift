import HarmonyHSR

/// Splits a git-format unified diff (`git diff`, `gh pr diff`) into changed
/// files with their hunks.
enum GitDiffParser {
  static func files(in diff: String) -> [HSRChangedFile] {
    var files: [HSRChangedFile] = []
    var current: FileBuilder?
    for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
      if line.hasPrefix("diff --git ") {
        if let current { files.append(current.file) }
        current = FileBuilder(header: String(line))
        continue
      }
      current?.read(String(line))
    }
    if let current { files.append(current.file) }
    return files
  }

  /// The lines of the new file a hunk shows (added and context lines), which
  /// are the lines GitHub accepts review comments on.
  static func commentableLines(in patch: String) -> Set<Int> {
    var lines: Set<Int> = []
    var next = 0
    for line in patch.split(separator: "\n", omittingEmptySubsequences: false) {
      if line.hasPrefix("@@") {
        let plus = line.split(separator: " ").first { $0.hasPrefix("+") }
        next = plus.flatMap { Int($0.dropFirst().split(separator: ",").first ?? "") } ?? 0
      } else if line.hasPrefix("+") || line.hasPrefix(" ") {
        lines.insert(next)
        next += 1
      }
    }
    return lines
  }

  private struct FileBuilder {
    var oldPath: String
    var newPath: String
    var status: HSRChangedFile.Status = .modified
    var hunks: [String] = []
    var binary = false

    init(header: String) {
      // `diff --git a/<old> b/<new>`; the `---`/`+++` and rename lines below
      // correct the paths when they hold spaces.
      let paths = header.dropFirst("diff --git ".count)
      if let split = paths.firstRange(of: " b/") {
        oldPath = String(paths[paths.startIndex..<split.lowerBound].dropFirst(2))
        newPath = String(paths[split.upperBound...])
      } else {
        oldPath = String(paths)
        newPath = String(paths)
      }
    }

    mutating func read(_ line: String) {
      if !hunks.isEmpty || line.hasPrefix("@@") {
        hunks.append(line)
      } else if line.hasPrefix("new file mode") {
        status = .added
      } else if line.hasPrefix("deleted file mode") {
        status = .deleted
      } else if line.hasPrefix("rename from ") {
        status = .renamed
        oldPath = String(line.dropFirst("rename from ".count))
      } else if line.hasPrefix("rename to ") {
        newPath = String(line.dropFirst("rename to ".count))
      } else if line.hasPrefix("+++ b/") {
        newPath = String(line.dropFirst("+++ b/".count))
      } else if line.hasPrefix("--- a/") {
        oldPath = String(line.dropFirst("--- a/".count))
      } else if line.hasPrefix("Binary files ") {
        binary = true
      }
    }

    var file: HSRChangedFile {
      var lines = hunks
      while lines.last == "" { lines.removeLast() }
      let patch: String? = binary ? nil : lines.joined(separator: "\n")
      switch status {
      case .deleted: return HSRChangedFile(path: oldPath, status: .deleted, patch: patch)
      case .renamed: return HSRChangedFile(path: newPath, status: .renamed, previousPath: oldPath, patch: patch)
      case .added, .modified: return HSRChangedFile(path: newPath, status: status, patch: patch)
      }
    }
  }
}
