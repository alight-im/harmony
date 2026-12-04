/// Markdown cut into pieces that can be parsed and laid out one by one: a
/// blank line ends a piece, unless what follows still belongs to it (an open
/// code fence, an indented line, the next item of a list).
///
/// Growing text is scanned only from its last piece on, so a reply being
/// written costs as much as that piece, however long the reply is.
public struct MarkdownPieces: Sendable, Equatable {
  /// The pieces nothing more can change.
  public private(set) var settled: [String] = []
  /// The piece still being written.
  public private(set) var tail = ""
  /// Where ``tail`` starts in the text, in UTF-8 bytes.
  public private(set) var settledBytes = 0

  public init(_ text: String = "") {
    extend(to: text)
  }

  /// Every piece, in order.
  public var all: [String] { tail.isEmpty ? settled : settled + [tail] }

  /// Takes `text`, which must begin with the text taken before.
  public mutating func extend(to text: String) {
    let bytes = text.utf8
    guard bytes.count >= settledBytes else { return }
    let rest = String(decoding: bytes.dropFirst(settledBytes), as: UTF8.self)
    let lines = rest.split(separator: "\n", omittingEmptySubsequences: false)
    var pieceStart = 0
    var offset = 0
    var fence: Character?
    var sawBlank = false
    var inList = false
    var content = false
    for (index, line) in lines.enumerated() {
      let trimmed = line.drop { $0 == " " || $0 == "\t" }
      // Only a line that is whole, or long enough to tell what it is, ends a
      // piece: a "1" may yet become the next item of a list.
      let isTellable = index < lines.count - 1 || line.utf8.count >= 8
      if fence == nil, sawBlank, content, isTellable, !trimmed.isEmpty,
        line.first != " ", line.first != "\t", !(inList && Self.isListItem(trimmed))
      {
        let piece = String(decoding: rest.utf8.dropFirst(pieceStart).prefix(offset - pieceStart), as: UTF8.self)
        settled.append(Self.trimmingEnd(piece))
        settledBytes += offset - pieceStart
        pieceStart = offset
        inList = false
      }
      if let open = fence {
        if trimmed.hasPrefix(String(repeating: open, count: 3)) { fence = nil }
      } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
        fence = trimmed.first
      }
      if trimmed.isEmpty {
        sawBlank = true
      } else {
        sawBlank = false
        content = true
        if Self.isListItem(trimmed) { inList = true }
      }
      offset += line.utf8.count + 1
    }
    tail = Self.trimmingEnd(String(decoding: rest.utf8.dropFirst(pieceStart), as: UTF8.self))
  }

  private static func trimmingEnd(_ text: String) -> String {
    var text = text
    while let last = text.last, last.isNewline { text.removeLast() }
    return text
  }

  static func isListItem(_ line: Substring) -> Bool {
    if let first = line.first, "-*+".contains(first) { return line.dropFirst().first == " " }
    let digits = line.prefix { $0.isNumber }
    guard !digits.isEmpty else { return false }
    let after = line.dropFirst(digits.count)
    guard let mark = after.first, mark == "." || mark == ")" else { return false }
    return after.dropFirst().first == " "
  }
}
