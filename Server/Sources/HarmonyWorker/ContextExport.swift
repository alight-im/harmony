import AI
import Foundation
import HarmonyCore
import KwiftDB
import Logging

/// Writes one reply's model requests as Markdown files of a context export
/// session (docs/DATA.md, Context export).
///
/// One exporter belongs to one reply: its files land in the session's
/// directory named by the request's time, the conversation and the round.
/// A write that fails is logged and nothing else: recording never fails a
/// reply.
struct ContextExport: Sendable {
  /// The session's directory: `<exports>/<owner>/<session>`.
  let directory: URL
  let conversation: String
  let logger: Logger
  /// Milliseconds since 1970.
  let now: @Sendable () -> Int64

  /// The exporter for `reply` of `owner`'s `conversation`, when the account
  /// is recording: its `recordings` row read once, as the reply starts.
  static func attach(
    owner: String,
    conversation: String,
    exports: URL?,
    database: Database,
    logger: Logger,
    now: @escaping @Sendable () -> Int64
  ) async -> (@Sendable (AI.Request, Int) async -> Void)? {
    guard let exports else { return nil }
    let row: RecordingRecord?
    do {
      row = try await WorkerReads.read(database) { rows in
        try await rows.find(RecordingRecord.Key(owner: owner))
      }
    } catch {
      logger.error("context export state read failed", metadata: ["owner": "\(owner)", "error": "\(error)"])
      return nil
    }
    guard let row, row.recording, let session = row.session else { return nil }
    let export = ContextExport(
      directory: exports.appending(path: owner, directoryHint: .isDirectory)
        .appending(path: session, directoryHint: .isDirectory),
      conversation: conversation,
      logger: logger,
      now: now
    )
    return { request, round in await export.record(request, round: round) }
  }

  /// Renders the request and writes it to its file.
  func record(_ request: AI.Request, round: Int) async {
    let file = directory.appending(path: "\(now())-\(conversation)-r\(round).md")
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try AgentRequestMarkdown.render(request, round: round).write(to: file, atomically: true, encoding: .utf8)
    } catch {
      logger.error(
        "context export write failed",
        metadata: ["file": "\(file.path)", "error": "\(error)"])
    }
  }
}
