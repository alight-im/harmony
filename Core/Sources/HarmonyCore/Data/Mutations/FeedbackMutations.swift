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
    guard !trimmed.isEmpty || save.screenshot != nil else { throw FunctionFailure.refused("an empty report") }
    guard save.text.count <= Check.maximumText else { throw FunctionFailure.refused("report too long") }
    guard (save.diagnostics?.count ?? 0) <= FeedbackReportSave.maximumDiagnostics else {
      throw FunctionFailure.refused("diagnostics too long")
    }
    let rows = HarmonyRows(run)
    guard try await rows.find(FeedbackReportRecord.Key(owner: owner, report: save.report)) == nil else {
      return .text(save.report)
    }
    try await rows.save(FeedbackReportRecord(owner: owner, save: save))
    logger.notice("feedback report", metadata: [
      "owner": "\(owner)", "report": "\(save.report)", "kind": "\(save.kind.rawValue)", "screen": "\(save.screen)",
      "app": "\(save.app)", "device": "\(save.device)", "screenshot": "\(save.screenshot ?? "-")",
      "text": "\(save.text.prefix(500))",
    ])
    return .text(save.report)
  }

  private static let logger = Logger(label: "harmony.feedback")
}
