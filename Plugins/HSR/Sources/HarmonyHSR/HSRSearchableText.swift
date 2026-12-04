#if !os(WASI)
  import Foundation
  import KwiftLog

  /// A file's bytes known to be valid UTF-8, with the offsets of its lines,
  /// so a search reads only the lines it reports.
  ///
  /// Lines follow what a search has always treated as one: the text after a
  /// leading byte order mark, split at `\n`, with one trailing `\r` dropped
  /// from each line and no empty line after a final `\n`.
  struct HSRSearchableText: Sendable {
    /// The whole file, byte order mark included.
    private let data: Data
    /// Where the text starts: after the byte order mark, if there is one.
    private let bodyStart: Int
    /// The offset of each line's first byte.
    private let lineStarts: [Int]

    /// The file's text, or nil when `data` is not valid UTF-8. Validation
    /// reads the bytes in place; nothing is decoded until a line is asked for.
    init?(validating data: Data) {
      let bodyStart = data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
      let isValid = data.withUnsafeBytes { raw in
        raw.withMemoryRebound(to: UInt8.self) { bytes in
          do {
            _ = try UTF8Span(validating: UnsafeBufferPointer(rebasing: bytes[bodyStart...]).span)
            return true
          } catch {
            // Not text: the search skips the file, as it always has.
            #log(.debug, "file skipped by the search: not UTF-8", in: "harmony.hsr.search") {
              "error" => "\(error)"
            }
            return false
          }
        }
      }
      guard isValid else { return nil }
      self.data = data
      self.bodyStart = bodyStart
      lineStarts = data.withUnsafeBytes { raw in Self.lineStarts(in: raw, from: bodyStart) }
    }

    /// The whole text after the byte order mark.
    var contents: String {
      data.withUnsafeBytes { raw in
        String(decoding: UnsafeRawBufferPointer(rebasing: raw[bodyStart...]), as: UTF8.self)
      }
    }

    /// The number of lines.
    var lineCount: Int { lineStarts.count }

    /// The line holding byte `offset`, its `\n` included, or nil before the
    /// first line or after the last.
    func line(containing offset: Int) -> Int? {
      guard let first = lineStarts.first, offset >= first, offset < data.count else { return nil }
      var low = 0
      var high = lineStarts.count
      while high - low > 1 {
        let middle = (low + high) / 2
        if lineStarts[middle] <= offset { low = middle } else { high = middle }
      }
      return low
    }

    /// The bytes of line `index`, without its `\n` and trailing `\r`.
    func byteRange(ofLine index: Int) -> Range<Int> {
      let start = lineStarts[index]
      var end = index + 1 < lineStarts.count ? lineStarts[index + 1] - 1 : data.count
      if index + 1 == lineStarts.count, end > start, data[end - 1] == 0x0A { end -= 1 }
      if end > start, data[end - 1] == 0x0D { end -= 1 }
      return start..<end
    }

    /// The offset where the line after `index` starts, or the end of the file.
    func start(ofLineAfter index: Int) -> Int {
      index + 1 < lineStarts.count ? lineStarts[index + 1] : data.count
    }

    /// Line `index`, without its `\n` and trailing `\r`.
    func line(_ index: Int) -> String {
      let range = byteRange(ofLine: index)
      return data.withUnsafeBytes { raw in
        String(decoding: UnsafeRawBufferPointer(rebasing: raw[range]), as: UTF8.self)
      }
    }

    /// Whether line `index` holds a byte outside ASCII.
    func lineHasNonASCII(_ index: Int) -> Bool {
      data[byteRange(ofLine: index)].contains { $0 >= 0x80 }
    }

    /// The offset of each line's first byte from `start` on: one after each
    /// `\n`, without an empty line after a final `\n`.
    private static func lineStarts(in bytes: UnsafeRawBufferPointer, from start: Int) -> [Int] {
      guard let base = bytes.baseAddress, start < bytes.count else { return [] }
      var starts = [start]
      var position = start
      while position < bytes.count, let found = memchr(base + position, 0x0A, bytes.count - position) {
        position = base.distance(to: UnsafeRawPointer(found)) + 1
        if position < bytes.count { starts.append(position) }
      }
      return starts
    }
  }
#endif
