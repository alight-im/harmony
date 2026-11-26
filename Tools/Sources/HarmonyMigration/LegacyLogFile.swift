import Foundation

/// Reads a whole V1 log through `LegacyLogReader`, reporting damaged lines.
enum LegacyLogFile {
  /// Calls `body` with every good record of the log at `url`, in order.
  ///
  /// A file that does not exist has no records. Damaged lines, a torn tail
  /// and text that needed UTF-8 replacement go to `report`, located by `label`.
  static func forEachRecord(
    at url: URL,
    label: String,
    report: MigrationReport,
    _ body: (LegacyValue) async throws -> Void
  ) async throws {
    guard FileManager.default.fileExists(atPath: url.path) else { return }
    await report.count("log-files-read")
    for try await event in LegacyLogReader(url: url) {
      switch event {
      case .record(let value, let line, let lossy):
        if lossy { await report.issue(.warning, "\(label):\(line)", "invalid UTF-8 replaced with U+FFFD") }
        try await body(value)
      case .damaged(let line, let reason):
        await report.count("skipped.damaged-lines")
        await report.issue(.skipped, "\(label):\(line)", "damaged line (\(reason)); V1 skips it too")
      case .tornTail(let line, let bytes):
        await report.count("skipped.torn-tails")
        await report.issue(.skipped, "\(label):\(line)", "torn tail of \(bytes) bytes; V1 ignores it too")
      }
    }
  }
}
