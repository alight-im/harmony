import Foundation

/// Reads a log file: its last lines, and new lines as they are appended.
public struct LogReader: Sendable {
  /// The log file.
  public let url: URL

  /// Creates a reader over `url`.
  public init(url: URL) {
    self.url = url
  }

  /// The last `count` lines, or none when the file is missing.
  ///
  /// - Throws: The error of reading a file that exists but cannot be read.
  public func tail(lines count: Int) throws -> [String] {
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    let text = try String(contentsOf: url, encoding: .utf8)
    return Array(text.split(separator: "\n", omittingEmptySubsequences: false).dropLast(text.hasSuffix("\n") ? 1 : 0).suffix(count).map(String.init))
  }

  /// Lines appended from now on; ends only when the task is cancelled.
  public func follow(pollInterval: Duration = .milliseconds(250)) -> LogFollower {
    LogFollower(url: url, pollInterval: pollInterval)
  }
}

/// An `AsyncSequence` of the lines appended to a log, tolerating truncation
/// and a file that appears later.
public struct LogFollower: AsyncSequence {
  public typealias Element = String

  let url: URL
  let pollInterval: Duration

  public func makeAsyncIterator() -> Iterator {
    Iterator(url: url, pollInterval: pollInterval, offset: nil, pending: "", lines: [])
  }

  /// The size of the file at `url`: zero while there is no such file.
  static func size(of url: URL) throws -> UInt64 {
    do {
      return (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
    } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
      return 0  // The file appears later, or was removed and will be made again.
    }
  }

  /// The iterator state: how far into the file it has read.
  public struct Iterator: AsyncIteratorProtocol {
    let url: URL
    let pollInterval: Duration
    /// Where the next read starts; nil until the first `next()` measures the file.
    var offset: UInt64?
    var pending: String
    var lines: [String]

    public mutating func next() async throws -> String? {
      if offset == nil { offset = try LogFollower.size(of: url) }
      while lines.isEmpty {
        try Task.checkCancellation()
        try readMore()
        if lines.isEmpty {
          do { try await Task.sleep(for: pollInterval) } catch { return nil }
        }
      }
      return lines.removeFirst()
    }

    private mutating func readMore() throws {
      let size = try LogFollower.size(of: url)
      var start = offset ?? 0
      if size < start { start = 0 }
      offset = start
      guard size > start else { return }
      let handle = try FileHandle(forReadingFrom: url)
      let data: Data?
      do {
        try handle.seek(toOffset: start)
        data = try handle.readToEnd()
      } catch {
        throw handle.closeAfterFailure(error)
      }
      try handle.close()
      guard let data else { return }
      offset = start + UInt64(data.count)
      pending += String(decoding: data, as: UTF8.self)
      var parts = pending.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
      pending = parts.removeLast()
      lines.append(contentsOf: parts)
    }
  }
}
