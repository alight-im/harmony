#if !os(WASI)
  import Foundation

  /// Finds literals in a file's raw bytes, without decoding it: the
  /// host-side search's fast path, so a file that holds none of them costs a
  /// `memchr` scan and nothing else.
  ///
  /// Each literal is found by one anchor byte, the one least common in
  /// source text, which `memchr` scans for; the rest of the literal is then
  /// compared in place. Case-insensitive search folds ASCII letters only, so
  /// it takes ASCII literals only: that is all an ASCII literal can match on
  /// an ASCII line.
  struct HSRLiteralByteSearch: Sendable {
    /// The literals' bytes, ASCII letters lowercased when case-insensitive.
    private let literals: [[UInt8]]
    /// Each literal's anchor: the offset of the byte `memchr` scans for.
    private let anchors: [Int]
    /// Each literal's anchor bytes as they may appear in the file: the byte
    /// itself, and its other case for a letter when case-insensitive.
    private let anchorBytes: [[UInt8]]
    /// Whether ASCII letters match regardless of case.
    private let caseInsensitive: Bool

    /// Bytes most common in source text, most common first; an anchor is
    /// picked as far from the front of this list as the literal allows.
    private static let commonBytes = Array(" etaoinsrlcdhupmfgyb.,()\"=;:/_-\n\t".utf8)

    /// A search for any of `literals`, or nil when one of them is empty, or
    /// is not plain ASCII while `caseInsensitive` asks for Unicode case
    /// folding, which a byte-level search cannot do.
    init?(literals: [String], caseInsensitive: Bool) {
      guard !literals.isEmpty else { return nil }
      var folded: [[UInt8]] = []
      for literal in literals {
        let bytes = Array(literal.utf8)
        guard !bytes.isEmpty, !caseInsensitive || bytes.allSatisfy({ $0 < 0x80 }) else { return nil }
        folded.append(caseInsensitive ? bytes.map(Self.lowercased) : bytes)
      }
      self.literals = folded
      self.caseInsensitive = caseInsensitive
      anchors = folded.map(Self.anchor)
      anchorBytes = zip(folded, anchors).map { literal, anchor in
        let byte = literal[anchor]
        return caseInsensitive && Self.isLetter(byte) ? [byte, byte & ~0x20] : [byte]
      }
    }

    /// Calls `body` with each occurrence of any literal in `bytes`, earliest
    /// first, from offset `start` on. `body` answers the offset to go on
    /// searching from, or nil to stop; the search always moves at least one
    /// byte past the start of the occurrence it reported.
    func forEachOccurrence(
      in bytes: UnsafeRawBufferPointer, from start: Int, _ body: (Range<Int>) throws -> Int?
    ) rethrows {
      guard let base = bytes.baseAddress else { return }
      // Where each anchor byte and each literal occurs next, kept between
      // occurrences so that no byte is scanned twice for the same anchor.
      // -1 means not looked up yet; `Int.max` means it does not occur again.
      var nextAnchor = anchorBytes.map { $0.map { _ in -1 } }
      var nextLiteral = literals.map { _ in -1 }
      var position = start
      while position < bytes.count {
        var earliest = Int.max
        var length = 0
        for index in literals.indices {
          if nextLiteral[index] < position {
            nextLiteral[index] = occurrence(of: index, in: base, count: bytes.count, from: position, anchors: &nextAnchor[index])
          }
          if nextLiteral[index] < earliest {
            earliest = nextLiteral[index]
            length = literals[index].count
          }
        }
        guard earliest != Int.max, let resume = try body(earliest..<(earliest + length)) else { return }
        position = max(resume, earliest + 1)
      }
    }

    /// The first offset at or after `start` where literal `index` occurs, or
    /// `Int.max` when it does not occur again.
    private func occurrence(
      of index: Int, in base: UnsafeRawPointer, count: Int, from start: Int, anchors nextAnchor: inout [Int]
    ) -> Int {
      let literal = literals[index]
      let anchor = anchors[index]
      let lastAnchor = count - literal.count + anchor
      var candidate = start + anchor
      while candidate <= lastAnchor {
        var found = Int.max
        for variant in nextAnchor.indices {
          if nextAnchor[variant] < candidate {
            nextAnchor[variant] = Self.offset(of: anchorBytes[index][variant], in: base, count: count, from: candidate)
          }
          found = min(found, nextAnchor[variant])
        }
        guard found <= lastAnchor else { return Int.max }
        let literalStart = found - anchor
        if matches(literal, in: base, at: literalStart) { return literalStart }
        candidate = found + 1
      }
      return Int.max
    }

    /// Whether `literal` is at `offset`, folding ASCII case when asked to.
    private func matches(_ literal: [UInt8], in base: UnsafeRawPointer, at offset: Int) -> Bool {
      for index in literal.indices {
        let byte = base.load(fromByteOffset: offset + index, as: UInt8.self)
        if (caseInsensitive ? Self.lowercased(byte) : byte) != literal[index] { return false }
      }
      return true
    }

    /// The offset of the first `byte` at or after `start`, or `Int.max`.
    private static func offset(of byte: UInt8, in base: UnsafeRawPointer, count: Int, from start: Int) -> Int {
      guard start < count, let found = memchr(base + start, Int32(byte), count - start) else { return Int.max }
      return base.distance(to: UnsafeRawPointer(found))
    }

    /// The offset in `literal` of its least common byte, preferring one that
    /// is not a letter, so a case-insensitive scan needs one `memchr`.
    private static func anchor(_ literal: [UInt8]) -> Int {
      // Lower is better: not a letter first, then the least common.
      let scores = literal.map { byte in
        let commonness = commonBytes.firstIndex(of: lowercased(byte)).map { commonBytes.count - $0 } ?? 0
        return (isLetter(byte) ? 1 : 0, commonness)
      }
      return scores.indices.min { scores[$0] < scores[$1] } ?? 0
    }

    /// Whether `byte` is an ASCII letter.
    private static func isLetter(_ byte: UInt8) -> Bool {
      (0x61...0x7A).contains(byte | 0x20)
    }

    /// `byte` with an ASCII uppercase letter turned lowercase.
    private static func lowercased(_ byte: UInt8) -> UInt8 {
      byte >= 0x41 && byte <= 0x5A ? byte | 0x20 : byte
    }
  }
#endif
