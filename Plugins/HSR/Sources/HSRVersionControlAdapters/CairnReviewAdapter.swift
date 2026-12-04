#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// Cairn's code review adapter (docs/REVIEW.md, Cairn): reads a changeset
/// request with `cairn review --json` and writes a decision as line
/// comments, one decision comment and path approvals, with the `cairn`
/// command line signed in on the computer.
public struct CairnReviewAdapter: HSRVersionControlAdapter {
  private let runner: any VersionControlCommandRunner
  private let ledger: any ReviewPublishLedger

  public init(runner: any VersionControlCommandRunner, ledger: any ReviewPublishLedger) {
    self.runner = runner
    self.ledger = ledger
  }

  public func snapshot(of change: HSRChangeReference) throws -> HSRChangeSnapshot {
    let review = try read(change)
    guard review.diff.revision == review.changeset.revisions else {
      throw VersionControlAdapterError.unsupportedChange(
        "cairn answered revision \(review.diff.revision)'s diff for a request at revision \(review.changeset.revisions).")
    }
    return HSRChangeSnapshot(
      reference: change, revision: "\(review.changeset.revisions)", title: review.changeset.title,
      description: review.changeset.description ?? "", author: review.changeset.author, base: "\(review.diff.base)",
      files: review.diff.files.map { file in
        let status: HSRChangedFile.Status = file.op == "delete" ? .deleted : file.before == nil ? .added : .modified
        return HSRChangedFile(path: file.path, status: status, patch: file.patch)
      })
  }

  public func publish(_ publishing: HSRReviewPublishing) throws -> HSRReviewPublication {
    let change = publishing.reference
    let review = try read(change)
    guard review.changeset.state != "landed", review.changeset.state != "abandoned" else {
      return HSRReviewPublication(
        outcome: .superseded, note: "The request is \(review.changeset.state); nothing was written.")
    }
    guard "\(review.changeset.revisions)" == publishing.revision else {
      return HSRReviewPublication(
        outcome: .superseded,
        note: "The request is at revision \(review.changeset.revisions), past the reviewed \(publishing.revision).")
    }
    let decision = publishing.decision
    var steps: [() throws -> Void] = []
    var inlined: Set<Int> = []
    for (index, finding) in decision.findings.enumerated() {
      guard let path = finding.path else { continue }
      inlined.insert(index)
      var arguments = [
        "comment", change.repository, change.change, ReviewDecisionText.finding(finding, review: publishing.review),
        "--path", path,
      ]
      if let line = finding.line { arguments += ["--line", "\(line)"] }
      steps.append { _ = try runner.output("cairn", arguments) }
    }
    let summary = ReviewDecisionText.decision(publishing, inlined: inlined)
    steps.append { _ = try runner.output("cairn", ["comment", change.repository, change.change, summary]) }
    let allFiles = review.diff.files.map(\.path)
    let reviewed = Set(decision.reviewedFiles)
    var approved = allFiles.filter(reviewed.contains)
    // Every file approved approves the request, which Cairn then queues to
    // land; only an approving decision may do that.
    let approvesRequest = decision.verdict == .approve && Set(approved) == Set(allFiles)
    if decision.verdict == .requestChanges, Set(approved) == Set(allFiles) { approved = [] }
    if !approved.isEmpty {
      let paths = approvesRequest ? [] : approved.flatMap { ["--path", $0] }
      steps.append { _ = try runner.output("cairn", ["approve", change.repository, change.change] + paths) }
    }
    try ReviewPublishSteps(review: publishing.review, ledger: ledger).run(steps)
    let verdict = decision.verdict == .approve ? "approved" : "changes requested"
    return HSRReviewPublication(
      outcome: .published,
      note: "\(verdict): \(inlined.count) line comments, \(approved.count) of \(allFiles.count) files approved")
  }

  private func read(_ change: HSRChangeReference) throws -> CairnReviewJSON {
    guard Int(change.change) != nil else {
      throw VersionControlAdapterError.unsupportedChange("A Cairn change is a request number, not \(change.change).")
    }
    return try runner.json(CairnReviewJSON.self, "cairn", ["review", change.repository, change.change, "--json"])
  }
}
