#if !os(WASI)
  import Foundation

  /// What a host-side search looks for, and how it finds the matching lines
  /// of one file as cheaply as their meaning allows.
  ///
  /// A line matches as it always has: a literal by `String.range(of:options:)`
  /// on the line, a regular expression by `NSRegularExpression` on the line.
  /// What changes is how few lines get that test:
  ///
  /// - A literal, a regular expression that is only literals joined by `|`
  ///   (such as `TODO|FIXME`), or one with a run of plain characters every
  ///   match holds (`Async` in `func\s+\w+Async`) is found in the file's
  ///   raw bytes first (``HSRLiteralByteSearch``); case-insensitively only
  ///   when it is ASCII. A file without it is never decoded, and only lines
  ///   holding it are split out. A literal's ASCII-only line matches on the
  ///   bytes alone; a line with other characters, and every line a regular
  ///   expression's literals turn up, is still confirmed with the line test.
  /// - A regular expression of any other kind decodes the file and tests the
  ///   whole text once with `anchorsMatchLines`, when its constructs cannot
  ///   match a line without matching the whole text; only a file that passes
  ///   is tested line by line. A case-insensitive non-ASCII literal is
  ///   tested line by line.
  ///
  /// The byte search finds a literal's own UTF-8 bytes, and those of its
  /// fully composed and fully decomposed forms: text that matches it only
  /// through other Unicode equivalences (a mix of composed and decomposed
  /// characters, the Kelvin sign for `K`) is not found.
  struct HSRSearchPattern: Sendable {
    private let literal: String
    private let options: String.CompareOptions
    /// The line test of a regular expression search.
    private let lineExpression: NSRegularExpression?
    /// The whole-text test of a regular expression search, nil when a match
    /// on the whole text says nothing about the lines.
    private let textExpression: NSRegularExpression?
    /// The byte search for the pattern's literals, nil when it has none.
    private let bytes: HSRLiteralByteSearch?

    /// How often a line-by-line scan checks the run's cancellation: often
    /// enough that a stopped run ends promptly, rare enough to cost nothing.
    private static let cancellationCheckLines = 8192

    init(_ pattern: String, regex: Bool, caseSensitive: Bool) throws {
      literal = pattern
      options = caseSensitive ? [] : [.caseInsensitive]
      guard regex else {
        lineExpression = nil
        textExpression = nil
        // A non-ASCII literal also matches its composed and decomposed
        // forms, as the line test does; the line test confirms each line.
        var forms = [pattern]
        for form in [pattern.precomposedStringWithCanonicalMapping, pattern.decomposedStringWithCanonicalMapping]
        where !forms.contains(where: { Array($0.utf8) == Array(form.utf8) }) {
          forms.append(form)
        }
        bytes = HSRLiteralByteSearch(literals: forms, caseInsensitive: !caseSensitive)
        return
      }
      let expressionOptions: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
      lineExpression = try NSRegularExpression(pattern: pattern, options: expressionOptions)
      textExpression = Self.matchesLinesInWholeText(pattern)
        ? try NSRegularExpression(pattern: pattern, options: expressionOptions.union(.anchorsMatchLines))
        : nil
      let literals = Self.literalAlternatives(pattern) ?? Self.requiredLiteral(in: pattern).map { [$0] }
      bytes = literals.flatMap { HSRLiteralByteSearch(literals: $0, caseInsensitive: !caseSensitive) }
    }

    /// The text of `data` and its matching lines, in order, or nil when the
    /// file has none or is not valid UTF-8. With `firstOnly`, only the first
    /// matching line.
    func matchingLines(
      in data: Data, firstOnly: Bool, checkCancelled: () throws -> Void
    ) throws -> (text: HSRSearchableText, lines: [Int])? {
      if let bytes { return try byteMatches(in: data, using: bytes, firstOnly: firstOnly, checkCancelled: checkCancelled) }
      guard let text = HSRSearchableText(validating: data), matchesSomewhere(text.contents) else { return nil }
      var lines: [Int] = []
      for index in 0..<text.lineCount {
        // A stopped run may not finish one huge file either.
        if index % Self.cancellationCheckLines == 0 { try checkCancelled() }
        guard matches(text.line(index)) else { continue }
        lines.append(index)
        if firstOnly { break }
      }
      return lines.isEmpty ? nil : (text, lines)
    }

    /// The lines holding one of the literals `bytes` finds, each confirmed
    /// by the line test unless the bytes alone decide it.
    private func byteMatches(
      in data: Data, using bytes: HSRLiteralByteSearch, firstOnly: Bool, checkCancelled: () throws -> Void
    ) throws -> (text: HSRSearchableText, lines: [Int])? {
      var text: HSRSearchableText?
      var lines: [Int] = []
      try data.withUnsafeBytes { raw in
        try bytes.forEachOccurrence(in: raw, from: 0) { occurrence in
          try checkCancelled()
          let decoded: HSRSearchableText
          if let text {
            decoded = text
          } else {
            // Decoded only once something is found: an invalid file is
            // skipped, as a file without matches is.
            guard let validated = HSRSearchableText(validating: data) else { return nil }
            text = validated
            decoded = validated
          }
          guard let line = decoded.line(containing: occurrence.lowerBound) else { return occurrence.lowerBound + 1 }
          // One that runs past its line's end is not on one line.
          guard occurrence.upperBound <= decoded.byteRange(ofLine: line).upperBound else {
            return occurrence.lowerBound + 1
          }
          if lineExpression != nil || decoded.lineHasNonASCII(line) {
            guard matches(decoded.line(line)) else { return decoded.start(ofLineAfter: line) }
          }
          lines.append(line)
          return firstOnly ? nil : decoded.start(ofLineAfter: line)
        }
      }
      guard let text, !lines.isEmpty else { return nil }
      return (text, lines)
    }

    /// Whether the whole text can hold a matching line: false only when no
    /// line of it can match. A case-insensitive non-ASCII literal gets no
    /// whole-text test: Unicode case folding over a whole file costs as much
    /// as testing its lines.
    private func matchesSomewhere(_ contents: String) -> Bool {
      if let textExpression {
        return textExpression.firstMatch(in: contents, range: NSRange(contents.startIndex..., in: contents)) != nil
      }
      return true
    }

    /// The line test.
    private func matches(_ line: String) -> Bool {
      if let lineExpression {
        return lineExpression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
      }
      return line.range(of: literal, options: options) != nil
    }

    /// The literals of a regular expression that is only literals joined by
    /// `|`, such as `TODO|FIXME`, or nil for any other.
    private static func literalAlternatives(_ pattern: String) -> [String]? {
      let syntax = Set("\\^$.|?*+()[]{}")
      let alternatives = pattern.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
      guard alternatives.allSatisfy({ !$0.isEmpty && !$0.contains(where: syntax.contains) }) else { return nil }
      return alternatives
    }

    /// The longest run of plain characters every match of `pattern` must
    /// hold, such as `Async` in `func\s+\w+Async`, or nil when it has none
    /// that is certain: with `|` outside a group, inline options or quoting,
    /// only characters outside groups and classes count, and one a
    /// quantifier makes optional does not.
    private static func requiredLiteral(in pattern: String) -> String? {
      guard !pattern.contains("\\Q") else { return nil }
      var rest = pattern[...]
      while let group = rest.range(of: "(?") {
        guard rest[group.upperBound...].hasPrefix(":") else { return nil }
        rest = rest[group.upperBound...]
      }
      let plain = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 _-:;,'\"/<>=!@#%&~`")
      var longest = ""
      var run = ""
      var depth = 0
      var inClass = false
      var characters = pattern.makeIterator()
      var previous: Character?
      func endRun() {
        if run.count > longest.count { longest = run }
        run = ""
      }
      while let character = characters.next() {
        defer { previous = character }
        if inClass {
          if character == "\\" { _ = characters.next() } else if character == "]" { inClass = false }
          continue
        }
        switch character {
        case "\\":
          endRun()
          _ = characters.next()
        case "[":
          endRun()
          inClass = true
          // A `]` right after `[` or `[^` is a member, not the end.
          var lookahead = characters
          if lookahead.next() == "^" { characters = lookahead }
          lookahead = characters
          if lookahead.next() == "]" { characters = lookahead }
        case "(":
          endRun()
          depth += 1
        case ")":
          endRun()
          depth = max(0, depth - 1)
        case "|":
          if depth == 0 { return nil }
        case "?", "*", "{":
          // The character before may be optional.
          if !run.isEmpty, previous.map(plain.contains) == true { run.removeLast() }
          endRun()
          if character == "{" {
            while let bound = characters.next(), bound != "}" {}
          }
        case "+":
          endRun()
        default:
          if depth == 0, plain.contains(character) { run.append(character) } else { endRun() }
        }
      }
      endRun()
      return longest.isEmpty ? nil : longest
    }

    /// Whether every line `pattern` matches on its own makes it match the
    /// whole text with `anchorsMatchLines` too, so a text without a match
    /// has no matching line. Constructs that look past a line's ends or
    /// cannot backtrack (lookbehind, negative lookahead, atomic groups,
    /// possessive quantifiers, whole-text anchors and inline options) make
    /// it false.
    private static func matchesLinesInWholeText(_ pattern: String) -> Bool {
      let unsafe = ["\\A", "\\z", "\\Z", "\\G", "*+", "++", "?+", "}+"]
      guard !unsafe.contains(where: pattern.contains) else { return false }
      var rest = pattern[...]
      while let group = rest.range(of: "(?") {
        guard rest[group.upperBound...].hasPrefix(":") else { return false }
        rest = rest[group.upperBound...]
      }
      return true
    }
  }
#endif
