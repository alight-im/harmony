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

  @Argument(help: "One report, by id.")
  var report: String?

  @Option(name: [.customLong("last"), .customShort("n")], help: "The newest this many (default 20).")
  var last = 20

  @Option(help: "The next page: reports older than this report (the id the previous page ends with).")
  var before: String?

  @Flag(help: "Every report, without --last.")
  var all = false

  @Flag(help: "Only reports not yet resolved.")
  var unresolved = false

  @Option(help: "Download report screenshots into this folder as <report>.jpg, <report>-2.jpg, etc.")
  var screenshots: String?

  @Flag(help: "Every account's reports, from harmonyd's journal on the box (the operator's view; text cut at 500 characters).")
  var everyAccount = false

  // `.unconditional`: a value such as `-30days` starts with a dash.
  @Option(parsing: .unconditional, help: "With --every-account: how far back, as journalctl reads it.")
  var since = "-30days"

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    guard !everyAccount || screenshots == nil else {
      throw ValidationError("--screenshots downloads only the signed-in account's reports, not --every-account.")
    }
    if everyAccount { return try await printJournal() }
    // One more than shown, to know whether a next page exists.
    let page = all ? nil : last
    let query = FeedbackReportsQuery(
      report: report, latest: page.map { $0 + 1 }, before: before, unresolved: unresolved ? true : nil)
    let folder = screenshots.map { URL(filePath: $0, directoryHint: .isDirectory) }
    let server = try connection.resolve()
    let (listed, more) = try await server.connect(timeout: folder == nil ? .seconds(30) : .seconds(600)) { connection in
      let found = try await connection.feedbackReports(query).synced()
      let shown = Array(found.prefix(page ?? found.count))
      if let folder { try await FeedbackScreenshots(server: server).download(shown, into: folder) }
      return (shown, found.count > shown.count)
    }
    try output.print(listed) {
      guard !listed.isEmpty else { return "(no reports)" }
      var text = listed.map(\.text).joined(separator: "\n\n")
      if more, let lastShown = listed.last { text += "\n\nmore: --before \(lastShown.report.report)" }
      return text
    }
  }

  private func printJournal() async throws {
    let script = BoxScript.logs(since: since, grep: "feedback report", lines: all ? 20_000 : last)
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
    for screenshot in report.allScreenshots { lines.append("  screenshot \(screenshot)") }
    lines.append("  " + report.text.replacingOccurrences(of: "\n", with: "\n  "))
    return lines.joined(separator: "\n")
  }
}
