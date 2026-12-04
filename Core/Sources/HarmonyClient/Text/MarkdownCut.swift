/// Where a piece of markdown still being written may be cut without showing a
/// half-written mark as plain characters.
enum MarkdownCut {
  /// Past this many bytes, a mark nothing has closed is taken as written.
  static let patience = 300

  /// How many UTF-8 bytes of `text` may show: `text` is the piece being
  /// written, up to the end of a word.
  static func safeLength(of text: Substring) -> Int {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    var starts: [Int] = []
    var offset = 0
    for line in lines {
      starts.append(offset)
      offset += line.utf8.count + 1
    }
    var fence: Character?
    var paragraphStart = 0
    for (index, line) in lines.enumerated() {
      let trimmed = line.drop { $0 == " " || $0 == "\t" }
      let isWhole = index < lines.count - 1
      if let open = fence {
        if trimmed.hasPrefix(String(repeating: open, count: 3)) {
          fence = nil
          paragraphStart = index + 1
        } else if !isWhole, !trimmed.isEmpty, trimmed.allSatisfy({ $0 == open }) {
          // Part of the closing fence.
          return starts[index]
        }
      } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
        // The fence shows once its line, with the language, is whole.
        guard isWhole else { return starts[index] }
        fence = trimmed.first
      } else if trimmed.isEmpty {
        paragraphStart = index + 1
      }
    }
    guard fence == nil,
      let lastIndex = lines.indices.last(where: { !lines[$0].allSatisfy(\.isWhitespace) })
    else { return text.utf8.count }
    let last = lines[lastIndex].drop { $0 == " " || $0 == "\t" }
    // A heading, list or quote mark whose words have not come.
    if last.allSatisfy({ "#>-*+|=`~ ".contains($0) }) || isNumberMark(last) { return starts[lastIndex] }
    // A table shows from its second row on, a row at a time.
    if last.hasPrefix("|") {
      var first = lastIndex
      while first > 0, lines[first - 1].drop(while: { $0 == " " }).hasPrefix("|") { first -= 1 }
      let isWhole = lastIndex < lines.count - 1
      if lastIndex - first + (isWhole ? 1 : 0) < 2 { return starts[first] }
      return isWhole ? text.utf8.count : starts[lastIndex]
    }
    guard paragraphStart < lines.count else { return text.utf8.count }
    let from = starts[paragraphStart]
    let paragraph = String(decoding: text.utf8.dropFirst(from), as: UTF8.self)
    guard let open = firstOpenMark(in: paragraph) else { return text.utf8.count }
    let cut = from + open
    return text.utf8.count - cut > patience ? text.utf8.count : cut
  }

  private static func isNumberMark(_ line: Substring) -> Bool {
    var line = line
    while line.last == " " { line.removeLast() }
    guard let mark = line.last, mark == "." || mark == ")" else { return false }
    let digits = line.dropLast()
    return !digits.isEmpty && digits.allSatisfy(\.isNumber)
  }

  /// The byte offset of the first emphasis, code or link mark of `text` that
  /// nothing closes yet.
  private static func firstOpenMark(in text: String) -> Int? {
    let characters = Array(text)
    var offsets: [Int] = []
    var offset = 0
    for character in characters {
      offsets.append(offset)
      offset += character.utf8.count
    }
    var open: [(mark: String, at: Int)] = []
    var index = 0
    func run(of character: Character, at start: Int) -> Int {
      var end = start
      while end < characters.count, characters[end] == character { end += 1 }
      return end - start
    }
    while index < characters.count {
      let character = characters[index]
      if let code = open.last, code.mark.hasPrefix("`") {
        if character == "`" {
          let length = run(of: "`", at: index)
          if length == code.mark.count { open.removeLast() }
          index += length
        } else {
          index += 1
        }
        continue
      }
      switch character {
      case "\\":
        index += 2
      case "`":
        let length = run(of: "`", at: index)
        open.append((String(repeating: "`", count: length), offsets[index]))
        index += length
      case "*", "_", "~":
        let length = min(run(of: character, at: index), 2)
        let mark = String(repeating: character, count: length)
        let before: Character = index > 0 ? characters[index - 1] : " "
        let after: Character = index + length < characters.count ? characters[index + length] : " "
        // A single "~" is only text, and "_" inside a word is too.
        let isText =
          (character == "~" && length == 1)
          || (character == "_" && (before.isLetter || before.isNumber) && (after.isLetter || after.isNumber))
        if !isText {
          if !before.isWhitespace, let match = open.lastIndex(where: { $0.mark == mark }) {
            open.removeSubrange(match...)
          } else if !after.isWhitespace {
            open.append((mark, offsets[index]))
          }
        }
        index += length
      case "[":
        open.append(("[", offsets[index]))
        index += 1
      case "]":
        guard let match = open.lastIndex(where: { $0.mark == "[" }) else {
          index += 1
          continue
        }
        let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil
        if next == "(" {
          var end = index + 2
          var depth = 1
          while end < characters.count, depth > 0 {
            if characters[end] == "(" { depth += 1 }
            if characters[end] == ")" { depth -= 1 }
            end += 1
          }
          guard depth == 0 else { return open.first?.at }
          open.removeSubrange(match...)
          index = end
        } else {
          // At the very end its "(" may still come.
          if next != nil { open.removeSubrange(match...) }
          index += 1
        }
      default:
        index += 1
      }
    }
    return open.first?.at
  }
}
