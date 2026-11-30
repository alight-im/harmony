import Foundation
import KwiftDB
import Logging

/// `harmony-feedback-send`: a report from an app's shake sheet, kept in
/// `feedback_reports` and written to the server's log (docs/DATA.md,
/// Feedback reports).
enum FeedbackMutations {
  static let send = MutationFunction(name: HarmonyMutationName.feedbackSend.rawValue, speculative: false) {
    run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(FeedbackReportSave.self, from: arguments)
    try Check.id(save.report, "report")
    let trimmed = save.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty || !save.allScreenshots.isEmpty else { throw FunctionFailure.refused("an empty report") }
    guard save.text.count <= Check.maximumText else { throw FunctionFailure.refused("report too long") }
    let rows = HarmonyRows(run)
    guard try await rows.find(FeedbackReportRecord.Key(owner: owner, report: save.report)) == nil else {
      return .text(save.report)
    }
    try await rows.save(FeedbackReportRecord(owner: owner, save: save))
    logger.notice("feedback report", metadata: [
      "owner": "\(owner)", "report": "\(save.report)", "kind": "\(save.kind.rawValue)",
      "severity": "\(save.severity.map { "\($0)" } ?? "-")", "screen": "\(save.screen)",
      "app": "\(save.app)", "device": "\(save.device)", "screenshots": "\(save.allScreenshots.joined(separator: ","))",
      "text": "\(save.text.prefix(500))",
    ])
    return .text(save.report)
  }

  /// `harmony-feedback-resolve`: marks one of the caller's reports resolved
  /// with a note, replacing an earlier resolution; refuses a report the
  /// caller does not have.
  static let resolve = MutationFunction(name: HarmonyMutationName.feedbackResolve.rawValue, speculative: false) { run, caller, arguments in
    let owner = try caller.owner
    let resolve = try Check.arguments(FeedbackResolve.self, from: arguments)
    try Check.id(resolve.report, "report")
    guard resolve.note.count <= 10_000 else { throw FunctionFailure.refused("the note is too long") }
    let rows = HarmonyRows(run)
    guard try await rows.find(FeedbackReportRecord.Key(owner: owner, report: resolve.report)) != nil else {
      throw FunctionFailure.refused("no feedback report \(resolve.report)")
    }
    try await rows.save(FeedbackResolutionRecord(owner: owner, report: resolve.report, note: resolve.note, resolved: resolve.at))
    return .text(resolve.report)
  }

  private static let logger = Logger(label: "harmony.feedback")
}
