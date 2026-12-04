#if os(macOS) || os(Linux)
/// Finds what would leave a script without ``Show``: the standard library's
/// and C's printing functions, and the standard streams by name
/// (PLUGIN_ARCHITECTURE.md, Showing results). Declaring
/// them unavailable does not work, as Swift then takes its own, so the script
/// is read before it is compiled.
///
/// Comments and the text of string literals are passed over, interpolations are
/// read as code, and a member (`x.print(…)`) or a function the script declares
/// itself is its own.
struct HSRScriptOutputCheck {
  /// One use of a printing function.
  struct Use: Equatable, Sendable {
    var name: String
    var line: Int
  }

  private static let refused: Set<String> = [
    "print", "debugPrint", "dump", "puts", "printf", "vprintf", "putchar", "stdout", "stderr",
  ]
  /// Refused as members of `FileHandle` alone: other types have their own.
  private static let streams: Set<String> = ["standardOutput", "standardError"]

  private enum Token {
    case word(String, line: Int)
    case mark(Character)
    /// A literal: something a `/` after it divides.
    case literal
  }

  private let source: [Character]
  private var index = 0
  private var line = 1
  private var tokens: [Token] = []

  private init(_ source: String) {
    // A "\r\n" is one character; counting it as a newline keeps the lines right.
    self.source = Array(source)
  }

  /// The script's uses of a printing function, in order.
  static func uses(in source: String) -> [Use] {
    var scanner = HSRScriptOutputCheck(source)
    scanner.scanCode(untilClosing: false)
    return scanner.found()
  }

  // MARK: Reading

  private func peek(_ offset: Int = 0) -> Character? {
    index + offset < source.count ? source[index + offset] : nil
  }

  private mutating func advance() {
    if source[index].isNewline { line += 1 }
    index += 1
  }

  /// Reads code until the end, or, inside an interpolation, until its `)`.
  private mutating func scanCode(untilClosing: Bool) {
    var depth = 0
    while let character = peek() {
      if character == "/", peek(1) == "/" {
        while let next = peek(), !next.isNewline { advance() }
      } else if character == "/", peek(1) == "*" {
        skipBlockComment()
      } else if character == "\"" || character == "#" && startsRawLiteral() {
        scanLiteral()
      } else if character == "/", startsRegex() {
        skipRegex()
      } else if character.isLetter || character == "_" || character == "$" {
        var word = ""
        while let next = peek(), next.isLetter || next.isNumber || next == "_" || next == "$" {
          word.append(next)
          advance()
        }
        tokens.append(.word(word, line: line))
      } else if character.isNumber {
        while let next = peek(), next.isLetter || next.isNumber || next == "_" { advance() }
        tokens.append(.literal)
      } else {
        advance()
        if character.isWhitespace || character == "`" { continue }
        if character == "(" { depth += 1 }
        if character == ")" {
          if untilClosing, depth == 0 { return }
          depth -= 1
        }
        tokens.append(.mark(character))
      }
    }
  }

  private mutating func skipBlockComment() {
    var depth = 0
    while let character = peek() {
      if character == "/", peek(1) == "*" {
        depth += 1
        advance()
      } else if character == "*", peek(1) == "/" {
        depth -= 1
        advance()
        if depth == 0 {
          advance()
          return
        }
      }
      advance()
    }
  }

  private func startsRawLiteral() -> Bool {
    var offset = 0
    while peek(offset) == "#" { offset += 1 }
    return peek(offset) == "\"" || peek(offset) == "/"
  }

  /// A string literal, or an extended regex literal, from its first `#` or quote.
  private mutating func scanLiteral() {
    var pounds = 0
    while peek() == "#" {
      pounds += 1
      advance()
    }
    if peek() == "/" {
      advance()
      while peek() != nil, !(peek() == "/" && closes(1, pounds)) { advance() }
      skip(1 + pounds)
      tokens.append(.literal)
      return
    }
    let quotes = peek(1) == "\"" && peek(2) == "\"" ? 3 : 1
    skip(quotes)
    while let character = peek() {
      if character == "\\", closes(1, pounds) {
        skip(1 + pounds)
        if peek() == "(" {
          advance()
          tokens.append(.mark("("))
          scanCode(untilClosing: true)
          tokens.append(.mark(")"))
        } else if peek() != nil {
          advance()
        }
      } else if character == "\"", (0..<quotes).allSatisfy({ peek($0) == "\"" }), closes(quotes, pounds) {
        skip(quotes + pounds)
        break
      } else {
        advance()
      }
    }
    tokens.append(.literal)
  }

  /// Whether `count` `#` stand at `offset`.
  private func closes(_ offset: Int, _ count: Int) -> Bool {
    (offset..<offset + count).allSatisfy { peek($0) == "#" }
  }

  private mutating func skip(_ count: Int) {
    for _ in 0..<count where peek() != nil { advance() }
  }

  /// Whether this `/` opens a bare regex literal: it follows no value, is not
  /// followed by a space, and another `/` ends it on the same line.
  private func startsRegex() -> Bool {
    switch tokens.last {
    case .literal: return false
    case .word(let word, _) where !["return", "case", "in", "try", "await"].contains(word): return false
    case .mark(let mark) where mark == ")" || mark == "]" || mark == "}" || mark == "?" || mark == "!": return false
    default: break
    }
    guard let next = peek(1), !next.isWhitespace else { return false }
    var offset = 1
    while let character = peek(offset), !character.isNewline {
      if character == "\\" { offset += 1 } else if character == "/" { return true }
      offset += 1
    }
    return false
  }

  private mutating func skipRegex() {
    advance()
    while let character = peek(), character != "/", !character.isNewline {
      if character == "\\" { advance() }
      if peek() != nil { advance() }
    }
    skip(1)
    tokens.append(.literal)
  }

  // MARK: Judging

  private func word(at index: Int) -> String? {
    guard tokens.indices.contains(index), case .word(let word, _) = tokens[index] else { return nil }
    return word
  }

  private func isMark(_ mark: Character, at index: Int) -> Bool {
    guard tokens.indices.contains(index), case .mark(let found) = tokens[index] else { return false }
    return found == mark
  }

  private func found() -> [Use] {
    var functions: Set<String> = []
    var values: Set<String> = []
    for index in tokens.indices {
      guard let name = word(at: index), Self.refused.contains(name) else { continue }
      switch word(at: index - 1) {
      case "func": functions.insert(name)
      case "let", "var", "case", "for": values.insert(name)
      default:
        // A parameter or a label: `f(_ dump: String)`, `{ dump in`.
        if isMark(":", at: index + 1), !isMark(".", at: index - 1) { values.insert(name) }
        if word(at: index + 1) == "in" { values.insert(name) }
      }
    }
    return tokens.indices.compactMap { index in
      guard case .word(let name, let line) = tokens[index] else { return nil }
      if Self.streams.contains(name), isMark(".", at: index - 1), word(at: index - 2) == "FileHandle" {
        return Use(name: "FileHandle.\(name)", line: line)
      }
      guard Self.refused.contains(name) else { return nil }
      // The standard library's own, named in full.
      if isMark(".", at: index - 1) {
        return word(at: index - 2) == "Swift" ? Use(name: "Swift.\(name)", line: line) : nil
      }
      if word(at: index - 1) == "func" || functions.contains(name) { return nil }
      // A label or a declaration.
      if isMark(":", at: index + 1) || ["let", "var", "case", "for"].contains(word(at: index - 1) ?? "") { return nil }
      // A variable of that name, not called.
      if values.contains(name), !isMark("(", at: index + 1) { return nil }
      return Use(name: name, line: line)
    }
  }
}
#endif
