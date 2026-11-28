@testable import HarmonyCore
import Testing

/// The decision's rules Harmony applies to the final review's answer
/// (docs/REVIEW.md, Harmony's model of a change).
@Suite("Review decision")
struct ReviewDecisionTests {
  static let snapshot = ChangeSnapshot(
    reference: ChangeReference(system: "cairn", repository: "tessera", change: "512"), revision: "3",
    title: "Fix the cache", description: "", author: "ada", base: "480",
    files: [
      ChangedFile(path: "A.swift", status: .modified, patch: "@@ -1,3 +1,4 @@\n a\n+b\n c\n d"),
      ChangedFile(path: "B.swift", status: .added, patch: "@@ -0,0 +1,2 @@\n+x\n+y"),
      ChangedFile(path: "C.swift", status: .deleted, patch: "@@ -1,1 +0,0 @@\n-z"),
    ])

  @Test func blockingFindingsDecideTheVerdictAndTheReviewedFiles() {
    let answer = ReviewAnswer(verdict: .approve, summary: "s", findings: [
      ReviewFinding(path: "A.swift", line: 2, severity: .blocking, text: "bug"),
      ReviewFinding(path: "B.swift", line: 1, severity: .advice, text: "name"),
    ])
    let decision = ReviewDecision(judging: answer, on: Self.snapshot)
    #expect(decision.verdict == .requestChanges)
    #expect(decision.reviewedFiles == ["B.swift", "C.swift"])
  }

  @Test func onlyAdviceApprovesEveryFile() {
    let answer = ReviewAnswer(verdict: .requestChanges, summary: "s", findings: [
      ReviewFinding(severity: .advice, text: "tests"),
    ])
    let decision = ReviewDecision(judging: answer, on: Self.snapshot)
    #expect(decision.verdict == .approve)
    #expect(decision.reviewedFiles == ["A.swift", "B.swift", "C.swift"])
  }

  @Test func aBlockingFindingOnTheWholeChangeLeavesNoFileReviewed() {
    let answer = ReviewAnswer(verdict: .requestChanges, summary: "s", findings: [
      ReviewFinding(severity: .blocking, text: "no migration"),
    ])
    #expect(ReviewDecision(judging: answer, on: Self.snapshot).reviewedFiles.isEmpty)
  }

  @Test func findingsArePlacedWhereTheChangeCanShowThem() {
    let answer = ReviewAnswer(verdict: .requestChanges, summary: "s", findings: [
      ReviewFinding(path: "Elsewhere.swift", line: 9, severity: .blocking, text: "broken caller"),
      ReviewFinding(path: "B.swift", line: 40, severity: .advice, text: "past the end"),
      ReviewFinding(path: "C.swift", line: 1, severity: .advice, text: "deleted"),
    ])
    let decision = ReviewDecision(judging: answer, on: Self.snapshot)
    #expect(decision.findings[0] == ReviewFinding(severity: .blocking, text: "`Elsewhere.swift`:9: broken caller"))
    #expect(decision.findings[1].line == nil && decision.findings[1].path == "B.swift")
    #expect(decision.findings[2].line == nil)
    #expect(decision.reviewedFiles.isEmpty)
  }

  @Test func snapshotsKeepTheirLimitsAndPathRules() {
    var snapshot = Self.snapshot
    snapshot.files.append(ChangedFile(path: "../etc/passwd", status: .added, patch: nil))
    #expect(throws: ReviewRefusal("The change names a path a review cannot use: ../etc/passwd")) {
      try snapshot.validate()
    }
  }

  @Test func theFirstMessagesCarryTheChangeAndTheReviews() throws {
    let messages = try ReviewMessages()
    let reviewer = try messages.reviewer(Self.snapshot, number: 2, count: 3)
    #expect(reviewer.contains("reviewer 2 of 3"))
    #expect(reviewer.contains("```diff\n@@ -1,3 +1,4 @@"))
    let session = ReviewSession(conversation: "c", role: .reviewer, number: 1, model: ModelRoute(provider: "openAI", model: "gpt"))
    let judge = try messages.judge(Self.snapshot, reports: [
      ReviewerReport(session: session, answer: ReviewAnswer(verdict: .approve, summary: "fine", findings: [])),
      ReviewerReport(session: ReviewSession(conversation: "d", role: .reviewer, number: 2, model: session.model),
        missing: "It was stopped."),
    ])
    #expect(judge.contains("### Review 1 (openAI/gpt)") && judge.contains("No review: It was stopped."))
  }
}
