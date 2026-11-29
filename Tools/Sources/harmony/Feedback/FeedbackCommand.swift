import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony feedback resolve <report> --note "…"`: marks one of the
/// account's feedback reports resolved (docs/CLI.md, Data). Reading them is
/// `harmony get feedback`.
struct FeedbackCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "feedback",
    abstract: "Resolve feedback reports (read them with `harmony get feedback`).",
    subcommands: [Resolve.self]
  )

  struct Resolve: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "resolve",
      abstract: "Mark a feedback report resolved, with what fixed it."
    )

    @Argument(help: "The report's id, or the start of one.")
    var report: String

    @Option(help: "What fixed it, or why it needs nothing.")
    var note: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let wanted = report
      let note = note
      let resolved = try await connection.resolve().connect { connection in
        let reports = try await connection.feedbackReports().synced()
        let matches = reports.filter { $0.report.report == wanted }
          + reports.filter { $0.report.report != wanted && $0.report.report.hasPrefix(wanted) }
        guard let match = matches.first else { throw FeedbackResolveFailure.noReport(wanted) }
        guard matches.count == 1 || match.report.report == wanted else {
          throw FeedbackResolveFailure.ambiguous(wanted, matches.map(\.report.report))
        }
        try await connection.resolveFeedback(FeedbackResolve(report: match.report.report, note: note, at: millisecondsNow()))
        return match.report.report
      }
      try output.print(["report": resolved, "resolved": "true"]) { "resolved \(resolved)" }
    }
  }
}

/// A report `resolve` cannot pick.
enum FeedbackResolveFailure: Error, CustomStringConvertible {
  case noReport(String)
  case ambiguous(String, [String])

  var description: String {
    switch self {
    case .noReport(let report): "no feedback report has the id \(report)"
    case .ambiguous(let report, let matches): "\(report) starts several reports' ids: \(matches.joined(separator: ", "))"
    }
  }
}
