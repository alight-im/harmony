import Foundation

/// Reads a V1 `.kten` log file, one line at a time, without loading it whole.
///
/// Each line is `<crc32 as 8 lowercase hex digits> <value text>`. The reader
/// follows `parse_log` in `Core/src/kten_log.cpp`: empty lines are ignored; a
/// line whose prefix, checksum or value is bad is reported as damaged; bytes
/// after the last newline are a torn tail. It opens the file read-only and
/// never writes, unlike V1's own `KtenLog::open`, which truncates a torn tail.
struct LegacyLogReader: AsyncSequence {
  typealias Element = LegacyLogEvent
  typealias Failure = any Error

  let url: URL

  func makeAsyncIterator() -> Iterator { Iterator(url: url) }

  struct Iterator: AsyncIteratorProtocol {
    private static let chunkSize = 1 << 20

    private let url: URL
    private var handle: FileHandle?
    private var buffer: [UInt8] = []
    private var start = 0
    private var searchFrom = 0
    private var line = 0
    private var finished = false

    fileprivate init(url: URL) { self.url = url }

    mutating func next() async throws -> LegacyLogEvent? {
      if handle == nil, !finished { handle = try FileHandle(forReadingFrom: url) }
      while true {
        if let newline = nextNewline() {
          let bytes = buffer[start..<newline]
          start = newline + 1
          searchFrom = start
          line += 1
          if bytes.isEmpty { continue }
          return Self.decode(bytes, line: line)
        }
        if finished {
          guard start < buffer.count else { return nil }
          let rest = buffer.count - start
          start = buffer.count
          line += 1
          return .tornTail(line: line, bytes: rest)
        }
        if start > 0 {
          buffer.removeSubrange(0..<start)
          searchFrom -= start
          start = 0
        }
        if let chunk = try handle?.read(upToCount: Self.chunkSize), !chunk.isEmpty {
          buffer.append(contentsOf: chunk)
        } else {
          finished = true
          try handle?.close()
          handle = nil
        }
      }
    }

    private mutating func nextNewline() -> Int? {
      var index = searchFrom
      while index < buffer.count {
        if buffer[index] == 0x0A { return index }
        index += 1
      }
      searchFrom = buffer.count
      return nil
    }

    private static func decode(_ line: ArraySlice<UInt8>, line number: Int) -> LegacyLogEvent {
      let base = line.startIndex
      guard line.count >= 9, line[base + 8] == 0x20 else { return .damaged(line: number, reason: "no checksum prefix") }
      var expected: UInt32 = 0
      for offset in 0..<8 {
        let byte = line[base + offset]
        let digit: UInt32
        switch byte {
        case 0x30...0x39: digit = UInt32(byte) - 0x30
        case 0x61...0x66: digit = UInt32(byte) - 0x61 + 10
        default: return .damaged(line: number, reason: "no checksum prefix")
        }
        expected = (expected << 4) | digit
      }
      let text = line[(base + 9)...]
      guard LegacyCRC32.checksum(text) == expected else { return .damaged(line: number, reason: "checksum does not match") }
      guard let parsed = LegacyTextParser.parse(text) else { return .damaged(line: number, reason: "value text does not parse") }
      return .record(parsed.value, line: number, lossy: parsed.lossy)
    }
  }
}
