import Foundation

/// The lines a monitor script prints, gathered from its output's chunks
/// until they are sent as events (docs/DATA.md, Monitor scripts).
struct MonitorLines: Sendable {
  private var partial = Data()
  private var completed: [String] = []

  /// Adds a chunk of output: each newline completes a line.
  mutating func append(_ chunk: Data) {
    partial.append(chunk)
    while let newline = partial.firstIndex(of: UInt8(ascii: "\n")) {
      let line = String(decoding: partial[partial.startIndex..<newline], as: UTF8.self)
      partial.removeSubrange(partial.startIndex...newline)
      completed.append(line.hasSuffix("\r") ? String(line.dropLast()) : line)
    }
  }

  /// Completes the last line even when the script did not print a newline.
  mutating func finish() -> Bool {
    guard !partial.isEmpty else { return false }
    append(Data([UInt8(ascii: "\n")]))
    return true
  }

  /// The lines completed since the last call, oldest first.
  mutating func takeCompleted() -> [String] {
    defer { completed = [] }
    return completed
  }
}
