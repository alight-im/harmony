#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Applies the V4A patch format used by GPT coding models to the selected
/// Work folder. Every path is resolved by HSR's scoped file system.
public enum HSRApplyPatchV4A {
  private static let begin = "*** Begin Patch"
  private static let end = "*** End Patch"
  private static let add = "*** Add File: "
  private static let delete = "*** Delete File: "
  private static let update = "*** Update File: "
  private static let move = "*** Move to: "
  private static let eof = "*** End of File"
  private static let environment = "*** Environment ID:"

  private enum Kind: Equatable {
    case add
    case delete
    case update
  }

  private struct Chunk {
    var context: String?
    var oldLines: [String] = []
    var newLines: [String] = []
    var endsAtEOF = false
  }

  private struct Hunk {
    var kind: Kind
    var path: String
    var destination: String?
    var contents = ""
    var chunks: [Chunk] = []
  }

  private struct Change {
    var kind: Kind
    var path: String
    var destination: String?
    var original: String?
    var contents: String?
  }

  private struct WrittenFile {
    var path: String
    var original: String?
  }

  private struct RemovedFile {
    var path: String
    var contents: String
  }

  /// Validates a complete V4A patch before changing any file. Add, delete,
  /// update, and move hunks are supported; update hunks use Codex's lenient
  /// context matching for whitespace and typographic punctuation.
  public static func apply(_ patch: String, in files: HSRFileSystem) throws -> String {
    let hunks = try parse(patch)
    guard !hunks.isEmpty else { throw PatchError.invalid(.noOperations) }

    var changes: [Change] = []
    var targets = Set<String>()
    for hunk in hunks {
      let sourceURL = try files.url(hunk.path)
      let source = sourceURL.resolvingSymlinksInPath().path(percentEncoded: false)
      guard targets.insert(source).inserted else {
        throw PatchError.invalid(.repeatedTarget(hunk.path))
      }

      switch hunk.kind {
      case .add:
        guard try exists(hunk.path, in: files) == false else {
          throw PatchError.invalid(.fileExists(hunk.path))
        }
        changes.append(Change(kind: .add, path: hunk.path, destination: nil, original: nil, contents: hunk.contents))
      case .delete:
        let original = try read(hunk.path, in: files)
        changes.append(Change(kind: .delete, path: hunk.path, destination: nil, original: original, contents: nil))
      case .update:
        let original = try read(hunk.path, in: files)
        let updated = try updatedContents(original, path: hunk.path, chunks: hunk.chunks)
        if let destination = hunk.destination, destination != hunk.path {
          let destinationURL = try files.url(destination)
          let target = destinationURL.resolvingSymlinksInPath().path(percentEncoded: false)
          guard targets.insert(target).inserted else {
            throw PatchError.invalid(.repeatedTarget(destination))
          }
          guard try exists(destination, in: files) == false else {
            throw PatchError.invalid(.destinationExists(destination))
          }
        }
        let destination = hunk.destination == hunk.path ? nil : hunk.destination
        changes.append(
          Change(
            kind: .update, path: hunk.path, destination: destination,
            original: original, contents: updated))
      }
    }

    var written: [WrittenFile] = []
    var removed: [RemovedFile] = []
    do {
      for change in changes {
        guard change.kind != .delete, let contents = change.contents else { continue }
        let path = change.destination ?? change.path
        try files.write(contents, to: path)
        written.append(WrittenFile(path: path, original: change.destination == nil ? change.original : nil))
      }
      for change in changes where change.kind == .delete || change.destination != nil {
        guard let original = change.original else { continue }
        try files.delete(change.path)
        removed.append(RemovedFile(path: change.path, contents: original))
      }
    } catch {
      let applyingError = String(describing: error)
      var rollbackErrors: [String] = []
      for file in removed.reversed() {
        do {
          try files.write(file.contents, to: file.path)
        } catch {
          rollbackErrors.append("restore \(file.path): \(error)")
        }
      }
      for file in written.reversed() {
        do {
          if let original = file.original {
            try files.write(original, to: file.path)
          } else {
            try files.delete(file.path)
          }
        } catch {
          rollbackErrors.append("undo \(file.path): \(error)")
        }
      }
      if rollbackErrors.isEmpty {
        throw PatchError.application(applyingError)
      }
      throw PatchError.application("\(applyingError); rollback also failed: \(rollbackErrors.joined(separator: "; "))")
    }

    let summary = changes.map { change -> String in
      switch (change.kind, change.destination) {
      case (.add, _): "A \(change.path)"
      case (.delete, _): "D \(change.path)"
      case (.update, .some(let destination)) where destination != change.path:
        "R \(change.path) -> \(destination)"
      case (.update, _): "M \(change.path)"
      }
    }
    return "Success. Updated the following files:\n" + summary.joined(separator: "\n")
  }

  private static func exists(_ path: String, in files: HSRFileSystem) throws -> Bool {
    let file = try files.url(path)
    return FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
  }

  private static func read(_ path: String, in files: HSRFileSystem) throws -> String {
    do {
      return try files.read(path)
    } catch {
      throw PatchError.read(path, String(describing: error))
    }
  }

  private static func parse(_ patch: String) throws -> [Hunk] {
    let trimmed = patch.trimmingCharacters(in: .whitespacesAndNewlines)
    var lines = splitLines(trimmed)
    if !hasBoundaries(lines) {
      let wrapped = lines.count >= 4
        && ["<<EOF", "<<'EOF'", "<<\"EOF\""].contains(lines.first)
        && (lines.last?.hasSuffix("EOF") ?? false)
      guard wrapped else { throw PatchError.invalid(.unwrapped(begin: begin, end: end)) }
      lines = Array(lines.dropFirst().dropLast())
      guard hasBoundaries(lines) else {
        throw PatchError.invalid(.unwrapped(begin: begin, end: end))
      }
    }

    var parser = Parser()
    for (index, line) in lines.enumerated() {
      try parser.process(line, number: index + 1)
    }
    guard parser.ended else { throw PatchError.invalid(.lastLine(end)) }
    return parser.hunks
  }

  private static func splitLines(_ text: String) -> [String] {
    guard !text.isEmpty else { return [] }
    var lines = text.components(separatedBy: "\n")
    if lines.last == "" { lines.removeLast() }
    return lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
  }

  private static func hasBoundaries(_ lines: [String]) -> Bool {
    guard let first = lines.first, let last = lines.last else { return false }
    return first.trimmingCharacters(in: .whitespacesAndNewlines) == begin
      && last.trimmingCharacters(in: .whitespacesAndNewlines) == end
  }

  private struct Parser {
    private enum Mode {
      case before
      case headers
      case adding
      case deleting
      case updating
      case ended
    }

    var hunks: [Hunk] = []
    private var mode = Mode.before
    private var environmentSeen = false

    var ended: Bool {
      if case .ended = mode { return true }
      return false
    }

    mutating func process(_ line: String, number: Int) throws {
      let stripped = line.trimmingCharacters(in: .whitespacesAndNewlines)
      switch mode {
      case .before:
        guard stripped == begin else { throw PatchError.invalid(.firstLine(begin)) }
        mode = .headers
      case .headers, .deleting:
        if try processHeader(stripped, number: number) { return }
        throw PatchError.invalidHunk(number, "expected an Add, Delete, or Update File header; got \(stripped)")
      case .adding:
        if try processHeader(stripped, number: number) { return }
        guard line.hasPrefix("+") else {
          throw PatchError.invalidHunk(number, "added file lines must start with +")
        }
        hunks[hunks.count - 1].contents += String(line.dropFirst()) + "\n"
      case .updating:
        try processUpdate(line, number: number)
      case .ended:
        guard stripped.isEmpty else { throw PatchError.invalid(.lastLine(end)) }
      }
    }

    private mutating func processHeader(_ line: String, number: Int) throws -> Bool {
      if case .headers = mode, line.hasPrefix(environment) {
        let identifier = String(line.dropFirst(environment.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !environmentSeen else { throw PatchError.invalid(.environmentRepeated) }
        guard !identifier.isEmpty else { throw PatchError.invalid(.environmentEmpty) }
        environmentSeen = true
        return true
      }
      if line == end {
        try ensureUpdateHasContent(line, number: number)
        mode = .ended
        return true
      }
      if line.hasPrefix(add) {
        try open(.add, path: String(line.dropFirst(add.count)), mode: .adding, number: number)
        return true
      }
      if line.hasPrefix(delete) {
        try open(.delete, path: String(line.dropFirst(delete.count)), mode: .deleting, number: number)
        return true
      }
      if line.hasPrefix(update) {
        try open(.update, path: String(line.dropFirst(update.count)), mode: .updating, number: number)
        return true
      }
      return false
    }

    private mutating func open(_ kind: Kind, path: String, mode next: Mode, number: Int) throws {
      try ensureUpdateHasContent(path, number: number)
      hunks.append(Hunk(kind: kind, path: path))
      mode = next
    }

    private mutating func ensureUpdateHasContent(_ line: String, number: Int) throws {
      guard let last = hunks.last, case .update = last.kind else { return }
      if last.chunks.isEmpty {
        throw PatchError.invalidHunk(number, "the update for \(last.path) has no hunks")
      }
      if let chunk = last.chunks.last, chunk.oldLines.isEmpty && chunk.newLines.isEmpty {
        throw PatchError.invalidHunk(number, "the update hunk contains no lines: \(line)")
      }
    }

    private mutating func processUpdate(_ line: String, number: Int) throws {
      let updateLine = HSRApplyPatchV4A.trimTrailing(line)
      if try processHeader(updateLine, number: number) { return }
      guard !hunks.isEmpty else { throw PatchError.invalidHunk(number, "an update has no file header") }

      let lastEmpty = hunks[hunks.count - 1].chunks.last.map {
        $0.oldLines.isEmpty && $0.newLines.isEmpty
      } ?? false
      let contextMarker = updateLine == "@@" || updateLine.hasPrefix("@@ ")
      if let chunk = hunks[hunks.count - 1].chunks.last, chunk.endsAtEOF {
        if updateLine.isEmpty { return }
        guard contextMarker else {
          throw PatchError.invalidHunk(number, "expected a @@ context marker after End of File")
        }
      }
      if hunks[hunks.count - 1].chunks.isEmpty, hunks[hunks.count - 1].destination == nil,
        updateLine.hasPrefix(move)
      {
        hunks[hunks.count - 1].destination = String(updateLine.dropFirst(move.count))
        return
      }
      if contextMarker && lastEmpty {
        throw PatchError.invalidHunk(number, "the context hunk contains no lines")
      }
      if updateLine == "@@" {
        hunks[hunks.count - 1].chunks.append(Chunk())
        return
      }
      if updateLine.hasPrefix("@@ ") {
        hunks[hunks.count - 1].chunks.append(Chunk(context: String(updateLine.dropFirst(3))))
        return
      }
      if updateLine == eof {
        guard !lastEmpty else { throw PatchError.invalidHunk(number, "the update hunk contains no lines") }
        if !hunks[hunks.count - 1].chunks.isEmpty {
          hunks[hunks.count - 1].chunks[hunks[hunks.count - 1].chunks.count - 1].endsAtEOF = true
        }
        return
      }

      let marker = line.first
      guard line.isEmpty || marker == " " || marker == "+" || marker == "-" else {
        throw PatchError.invalidHunk(number, "each update line must start with a space, +, or -")
      }
      if hunks[hunks.count - 1].chunks.isEmpty { hunks[hunks.count - 1].chunks.append(Chunk()) }
      let text = line.isEmpty ? "" : String(line.dropFirst())
      let index = hunks[hunks.count - 1].chunks.count - 1
      if marker != "+" { hunks[hunks.count - 1].chunks[index].oldLines.append(text) }
      if marker != "-" { hunks[hunks.count - 1].chunks[index].newLines.append(text) }
    }
  }

  private struct Replacement {
    var start: Int
    var oldCount: Int
    var newLines: [String]
  }

  private static func updatedContents(_ source: String, path: String, chunks: [Chunk]) throws -> String {
    let hadTrailingNewline = source.hasSuffix("\n")
    var lines = splitLines(source)
    var lineIndex = 0
    var replacements: [Replacement] = []

    for chunk in chunks {
      if let context = chunk.context {
        guard let found = seek([context], in: lines, from: lineIndex, atEOF: false) else {
          throw PatchError.verification("failed to find context \(context) in \(path)")
        }
        lineIndex = found + 1
      }
      if chunk.oldLines.isEmpty {
        replacements.append(Replacement(start: lines.count, oldCount: 0, newLines: chunk.newLines))
        continue
      }

      var oldLines = chunk.oldLines
      var newLines = chunk.newLines
      var found = seek(oldLines, in: lines, from: lineIndex, atEOF: chunk.endsAtEOF)
      if found == nil && oldLines.last == "" {
        oldLines.removeLast()
        if newLines.last == "" { newLines.removeLast() }
        found = seek(oldLines, in: lines, from: lineIndex, atEOF: chunk.endsAtEOF)
      }
      guard let found else {
        throw PatchError.verification("failed to find the expected lines in \(path):\n\(chunk.oldLines.joined(separator: "\n"))")
      }
      replacements.append(Replacement(start: found, oldCount: oldLines.count, newLines: newLines))
      lineIndex = found + oldLines.count
    }

    let ordered = replacements.enumerated().sorted { left, right in
      left.element.start == right.element.start
        ? left.offset < right.offset
        : left.element.start < right.element.start
    }.map(\.element)
    for replacement in ordered.reversed() {
      let end = min(lines.count, replacement.start + replacement.oldCount)
      if replacement.start < end { lines.removeSubrange(replacement.start..<end) }
      lines.insert(contentsOf: replacement.newLines, at: min(replacement.start, lines.count))
    }
    let updated = lines.joined(separator: "\n")
    return hadTrailingNewline && !lines.isEmpty ? updated + "\n" : updated
  }

  private static func seek(
    _ pattern: [String], in lines: [String], from start: Int, atEOF: Bool
  ) -> Int? {
    guard !pattern.isEmpty, lines.count >= pattern.count else { return nil }
    let last = lines.count - pattern.count
    let first = atEOF ? last : max(0, start)
    guard first <= last else { return nil }

    for mode in 0...3 {
      for index in first...last {
        var matches = true
        for offset in pattern.indices {
          if !sameLine(lines[index + offset], pattern[offset], mode: mode) {
            matches = false
            break
          }
        }
        if matches { return index }
      }
    }
    return nil
  }

  private static func sameLine(_ left: String, _ right: String, mode: Int) -> Bool {
    switch mode {
    case 0: left == right
    case 1: trimTrailing(left) == trimTrailing(right)
    case 2:
      left.trimmingCharacters(in: .whitespaces)
        == right.trimmingCharacters(in: .whitespaces)
    default: normalized(left) == normalized(right)
    }
  }

  private static func trimTrailing(_ value: String) -> String {
    String(value.reversed().drop(while: \.isWhitespace).reversed())
  }

  private static func normalized(_ line: String) -> String {
    var scalars = String.UnicodeScalarView()
    for scalar in line.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
      let value: Unicode.Scalar
      switch scalar.value {
      case 0x2010...0x2015, 0x2212: value = "-"
      case 0x2018...0x201B: value = "'"
      case 0x201C...0x201F: value = "\""
      default: value = scalar
      }
      scalars.append(value)
    }
    return String(scalars).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  private enum PatchProblem: Sendable, CustomStringConvertible {
    case noOperations
    case repeatedTarget(String)
    case fileExists(String)
    case destinationExists(String)
    case unwrapped(begin: String, end: String)
    case firstLine(String)
    case lastLine(String)
    case environmentRepeated
    case environmentEmpty

    var description: String {
      switch self {
      case .noOperations: "the patch contains no file operations"
      case .repeatedTarget(let path): "multiple operations target \(path)"
      case .fileExists(let path): "the file already exists: \(path)"
      case .destinationExists(let path): "the move destination already exists: \(path)"
      case .unwrapped(let begin, let end): "the patch must start with \(begin) and end with \(end)"
      case .firstLine(let begin): "the first line must be \(begin)"
      case .lastLine(let end): "the last line must be \(end)"
      case .environmentRepeated: "environment id was specified more than once"
      case .environmentEmpty: "environment id must not be empty"
      }
    }
  }

  private enum PatchError: Error, LocalizedError, Sendable {
    case invalid(PatchProblem)
    case invalidHunk(Int, String)
    case verification(String)
    case read(String, String)
    case application(String)

    var errorDescription: String? {
      switch self {
      case .invalid(let problem): "invalid patch: \(problem)"
      case .invalidHunk(let line, let reason): "invalid hunk at line \(line): \(reason)"
      case .verification(let reason): "apply_patch verification failed: \(reason)"
      case .read(let path, let reason): "could not read \(path): \(reason)"
      case .application(let reason): "could not apply the patch: \(reason)"
      }
    }
  }
}
