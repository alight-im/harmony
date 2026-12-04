#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HSRText
import HarmonyHSR

/// GitHub's code review adapter (docs/REVIEW.md, GitHub): reads a pull
/// request with `gh pr view` and `gh pr diff` and writes a decision as one
/// pull request review with line comments, then marks the reviewed files
/// viewed, with the `gh` command line signed in on the computer.
public struct GitHubReviewAdapter: HSRVersionControlAdapter {
  private let runner: any VersionControlCommandRunner
  private let ledger: any ReviewPublishLedger

  public init(runner: any VersionControlCommandRunner, ledger: any ReviewPublishLedger) {
    self.runner = runner
    self.ledger = ledger
  }

  public func snapshot(of change: HSRChangeReference) throws -> HSRChangeSnapshot {
    let pull = try view(change)
    let diff = try runner.output("gh", ["pr", "diff", change.change, "--repo", change.repository])
    return HSRChangeSnapshot(
      reference: change, revision: pull.headRefOid, title: pull.title, description: pull.body,
      author: pull.author.login, base: pull.baseRefName, url: pull.url, files: GitDiffParser.files(in: diff))
  }

  public func publish(_ publishing: HSRReviewPublishing) throws -> HSRReviewPublication {
    let change = publishing.reference
    let pull = try view(change)
    guard pull.headRefOid == publishing.revision else {
      return HSRReviewPublication(
        outcome: .superseded, url: pull.url,
        note: "The pull request's head is \(pull.headRefOid.prefix(12)), past the reviewed \(publishing.revision.prefix(12)).")
    }
    let files = GitDiffParser.files(in: try runner.output("gh", ["pr", "diff", change.change, "--repo", change.repository]))
    let viewer = try runner.output("gh", ["api", "user", "--jq", ".login"]).trimmingWhitespaceAndNewlines()
    let decision = publishing.decision
    var comments: [GitHubReviewBody.Comment] = []
    var inlined: Set<Int> = []
    for (index, finding) in decision.findings.enumerated() {
      guard let path = finding.path, let line = finding.line,
        let file = files.first(where: { $0.path == path }), let patch = file.patch,
        GitDiffParser.commentableLines(in: patch).contains(line)
      else { continue }
      inlined.insert(index)
      comments.append(.init(path: path, line: line, body: ReviewDecisionText.finding(finding, review: publishing.review)))
    }
    // GitHub refuses approving or requesting changes on one's own pull request.
    let own = viewer == pull.author.login
    let event = own ? "COMMENT" : decision.verdict == .approve ? "APPROVE" : "REQUEST_CHANGES"
    let body = GitHubReviewBody(
      commit_id: publishing.revision, event: event,
      body: ReviewDecisionText.decision(publishing, inlined: inlined), comments: comments)
    var steps: [() throws -> Void] = [{
      _ = try runner.output(
        "gh", ["api", "repos/\(change.repository)/pulls/\(change.change)/reviews", "--method", "POST", "--input", "-"],
        input: try JSONEncoder().encode(body))
    }]
    for path in decision.reviewedFiles {
      steps.append {
        _ = try runner.output("gh", [
          "api", "graphql", "-f",
          "query=mutation($id: ID!, $path: String!) { markFileAsViewed(input: {pullRequestId: $id, path: $path}) { clientMutationId } }",
          "-f", "id=\(pull.id)", "-f", "path=\(path)",
        ])
      }
    }
    try ReviewPublishSteps(review: publishing.review, ledger: ledger).run(steps)
    let verdict = decision.verdict == .approve ? "approved" : "changes requested"
    let ownNote = own ? " (posted as a comment: GitHub refuses a verdict on one's own pull request)" : ""
    return HSRReviewPublication(
      outcome: .published, url: pull.url,
      note: "\(verdict)\(ownNote): \(comments.count) line comments, \(decision.reviewedFiles.count) files viewed")
  }

  private func view(_ change: HSRChangeReference) throws -> GitHubPullRequestJSON {
    guard Int(change.change) != nil else {
      throw VersionControlAdapterError.unsupportedChange("A GitHub change is a pull request number, not \(change.change).")
    }
    return try runner.json(
      GitHubPullRequestJSON.self, "gh",
      ["pr", "view", change.change, "--repo", change.repository, "--json", GitHubPullRequestJSON.fields])
  }
}
