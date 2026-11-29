import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyManagement

/// `harmony get feedback`: the account's feedback reports from the apps'
/// shake sheet, newest first, each with whether it is resolved. Reports are
/// owner-scoped like every row: an account reads its own through sync. With
/// `--every-account`, the server operator reads every account's from the
/// `harmony.feedback` lines harmonyd writes to its journal, over the box
/// connection (docs/CLI.md, Data).
struct GetFeedbackCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "feedback",
    abstract: "List the account's feedback reports, newest first, with whether each is resolved."
  )

  @Option(name: .shortAndLong, help: "At most this many (default 50).")
  var limit = 50

  @Flag(help: "Every report, without the limit.")
  var all = false

  @Flag(help: "Only reports not yet resolved.")
  var unresolved = false

  @Option(help: "Download each listed report's screenshot into this folder as <report>.jpg.")
  var screenshots: String?

  @Flag(help: "Every account's reports, from harmonyd's journal on the box (the operator's view; text cut at 500 characters).")
  var everyAccount = false

  // `.unconditional`: a value such as `-30days` starts with a dash.
  @Option(parsing: .unconditional, help: "With --every-account: how far back, as journalctl reads it.")
  var since = "-30days"

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    if everyAccount { return try await printJournal() }
    let limit = all ? Int.max : limit
    let unresolved = unresolved
    let folder = screenshots.map { URL(filePath: $0, directoryHint: .isDirectory) }
    let server = try connection.resolve()
    let listed = try await server.connect(timeout: folder == nil ? .seconds(30) : .seconds(600)) { connection in
      let reports = try await connection.feedbackReports().synced()
      let shown = Array(reports.filter { !unresolved || $0.resolution == nil }.prefix(limit))
      if let folder { try await FeedbackScreenshots(server: server).download(shown, into: folder) }
      return shown
    }
    try output.print(listed) {
      listed.isEmpty ? "(no reports)" : listed.map(\.text).joined(separator: "\n\n")
    }
  }

  private func printJournal() async throws {
    let script = BoxScript.logs(since: since, grep: "feedback report", lines: all ? 20_000 : limit)
    let result: BoxOutput
    do {
      result = try await BoxConnection.production().run(script, timeout: .seconds(60))
    } catch BoxError.failed(_, 1, let tail) where tail.isEmpty {
      // grep found nothing: no reports in that time, not a failure.
      result = BoxOutput(status: 0, lines: [])
    }
    try output.print(result.lines) { result.lines.isEmpty ? "(no reports since \(since))" : result.text }
  }
}

extension FeedbackReportListing {
  /// The report's id, time, kind, severity, screen, app, whether it is
  /// resolved, and its text.
  var text: String {
    let severity = report.severity.map { "  severity \($0.rawValue)" } ?? ""
    let state = resolution.map { "resolved \($0.resolved.timestampText): \($0.note)" } ?? "unresolved"
    var lines = [
      "\(report.report)  \(report.created.timestampText)  \(report.kind.rawValue)\(severity)  \(state)",
      "  screen \(report.screen)  app \(report.app)  device \(report.device) (\(report.system))",
    ]
    if let conversation = report.conversation { lines.append("  conversation \(conversation)") }
    if let screenshot = report.screenshot { lines.append("  screenshot \(screenshot)") }
    lines.append("  " + report.text.replacingOccurrences(of: "\n", with: "\n  "))
    return lines.joined(separator: "\n")
  }
}
