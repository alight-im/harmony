/// Says how much of a streaming reply's text may show at a given time.
///
/// Synced text arrives in lumps that end anywhere. The pacer keeps it back
/// until a piece is whole, a sentence or a line, and lets one piece out at a
/// time, the next once the one before has mostly come in. When a lot waits it
/// lets out several together, so it never falls far behind. It never stops
/// inside a markdown mark. Only drawing is paced: everything else reads the
/// synced text.
///
/// Times are since any one origin of the caller's choosing.
public struct TextPacer: Sendable {
  /// A piece still not whole after this long shows the words it has.
  public static let patience: Duration = .milliseconds(1_500)
  /// How often ``release(at:)`` is worth calling.
  public static let step: Duration = .milliseconds(60)
  /// How long after a piece the next may start: the first is then in its place
  /// but for its last settling.
  public static let gap: Duration = .milliseconds(300)
  /// A shorter piece waits for the next, unless its paragraph ends.
  private static let shortest = 20
  /// With more than this many bytes waiting, half of them go together; with
  /// fewer, a third, which is mostly one or two sentences.
  private static let backlog = 600
  /// A run this long without a space may be cut anywhere.
  private static let longestWord = 40

  /// The synced text.
  public private(set) var target: String
  /// What shows, cut into pieces.
  public private(set) var pieces: MarkdownPieces
  /// How much of ``target`` shows, in UTF-8 bytes.
  public private(set) var releasedBytes: Int
  /// Whether anything has been let out since the start, so what comes in
  /// moves.
  public private(set) var hasReleased = false

  private var arrivals: [(bytes: Int, at: Duration)] = []
  private var hasEnded = false
  /// When the next piece may start.
  private var nextStart: Duration = .zero
  private var lastCheck: Duration = .zero

  /// A pacer that already shows `text`.
  public init(showing text: String = "") {
    target = text
    releasedBytes = text.utf8.count
    pieces = MarkdownPieces(text)
  }

  /// The part of ``target`` that shows.
  public var shown: String { String(decoding: target.utf8.prefix(releasedBytes), as: UTF8.self) }

  /// Whether some of the text does not show yet.
  public var isWaiting: Bool { releasedBytes < target.utf8.count }

  /// Whether ``release(at:)`` can get further without new text.
  public var needsAnother: Bool {
    guard isWaiting else { return false }
    return hasEnded || nextStart > lastCheck || (waitingSince.map { $0 + Self.patience > lastCheck } ?? false)
  }

  /// When the oldest text that does not show came.
  private var waitingSince: Duration? { arrivals.first { $0.bytes > releasedBytes }?.at }

  /// Takes the synced text as it is at `now`. Text that was replaced, not
  /// appended to, shows at once.
  public mutating func take(_ text: String, ended: Bool, at now: Duration) {
    hasEnded = ended
    guard text != target else { return }
    if text.utf8.starts(with: target.utf8) {
      target = text
      arrivals.append((text.utf8.count, now))
    } else if target.utf8.starts(with: text.utf8), releasedBytes <= text.utf8.count {
      target = text
      arrivals = arrivals.filter { $0.bytes < text.utf8.count } + [(text.utf8.count, now)]
    } else {
      target = text
      showAll()
    }
  }

  /// Shows everything at once.
  public mutating func showAll() {
    releasedBytes = target.utf8.count
    pieces = MarkdownPieces(target)
    arrivals = []
  }

  /// Lets out the next piece if it is due at `now`.
  public mutating func release(at now: Duration) {
    lastCheck = now
    let total = target.utf8.count
    guard releasedBytes < total, now >= nextStart else { return }
    let words = wordEnds()
    var ends = words.filter(\.isWhole).map(\.end)
    if hasEnded, ends.last != total { ends.append(total) }
    if ends.isEmpty, let since = waitingSince, since + Self.patience <= now, let last = words.last {
      ends = [last.end]
    }
    let waiting = total - releasedBytes
    let least = releasedBytes + waiting / (waiting > Self.backlog ? 2 : 3)
    // A piece that would end inside a mark waits for the one that closes it.
    for end in ends.drop(while: { $0 < least && $0 != ends.last }) {
      let safe = safeEnd(before: end)
      guard safe > releasedBytes else { continue }
      show(upTo: safe, at: now)
      return
    }
  }

  private func safeEnd(before end: Int) -> Int {
    if hasEnded, end == target.utf8.count { return end }
    let start = pieces.settledBytes
    let tail = String(decoding: target.utf8.dropFirst(start).prefix(end - start), as: UTF8.self)
    return start + MarkdownCut.safeLength(of: tail[...])
  }

  private mutating func show(upTo end: Int, at now: Duration) {
    nextStart = now + Self.gap
    releasedBytes = end
    hasReleased = true
    pieces.extend(to: shown)
    arrivals.removeAll { $0.bytes <= end }
  }

  /// Where the words that waiting text completes end, in UTF-8 bytes of
  /// ``target``, and whether a whole piece ends there. A word is complete once
  /// a space follows it; scripts without spaces are cut between characters.
  private func wordEnds() -> [(end: Int, isWhole: Bool)] {
    var ends: [(end: Int, isWhole: Bool)] = []
    var offset = releasedBytes
    var run = 0
    var spaced = false
    var newlines = 0
    /// Letters since the last whole piece.
    var letters = 0
    var closesSentence = false
    func add() {
      guard offset > releasedBytes else { return }
      let isWhole = newlines > 1 || (letters >= Self.shortest && (newlines > 0 || closesSentence))
      ends.append((offset, isWhole))
      if isWhole { letters = 0 }
    }
    for character in String(decoding: target.utf8.dropFirst(releasedBytes), as: UTF8.self) {
      if character.isWhitespace {
        spaced = true
        run = 0
        if character.isNewline { newlines += 1 }
      } else {
        if spaced || (run > 0 && Self.breaksAnywhere(character)) || run >= Self.longestWord {
          add()
          run = 0
        }
        spaced = false
        newlines = 0
        run += 1
        if Self.sentenceEnds.contains(character) {
          closesSentence = true
        } else if !Self.closers.contains(character) {
          closesSentence = false
        }
      }
      letters += 1
      offset += character.utf8.count
    }
    if spaced { add() }
    return ends
  }

  private static let sentenceEnds: Set<Character> = [".", "!", "?", "…", ":", "。", "！", "？"]
  /// What may stand between a sentence's end and the space after it.
  private static let closers: Set<Character> = ["*", "_", "`", "\"", "'", "”", "’", "»", ")", "]"]

  private static func breaksAnywhere(_ character: Character) -> Bool {
    guard let scalar = character.unicodeScalars.first else { return false }
    return scalar.properties.isIdeographic || (0x3040...0x30FF).contains(scalar.value)
  }
}
