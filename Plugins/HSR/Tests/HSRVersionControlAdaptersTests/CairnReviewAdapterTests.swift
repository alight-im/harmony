import Foundation
import HarmonyHSR
import HSRVersionControlAdapters
import Testing

/// Cairn's adapter against `cairn review --json` as Cairn prints it
/// (docs/REVIEW.md, Cairn).
@Suite("Cairn review adapter")
struct CairnReviewAdapterTests {
  static let review = """
    {"changeset":{"id":512,"title":"Fix the cache","description":"Loads expiry first.","author":"ada",
    "revisions":3,"state":"in review","approval":{"complete":false}},
    "diff":{"base":480,"revision":3,"kind":"push","files":[
    {"path":"Sources/A.swift","op":"put","before":"b1","after":"a1","patch":"@@ -1,2 +1,3 @@\\n a\\n+b\\n c"},
    {"path":"Sources/New.swift","op":"put","before":null,"after":"a2","patch":"@@ -0,0 +1,1 @@\\n+x"},
    {"path":"Old.swift","op":"delete","before":"b3","after":null,"patch":"@@ -1,1 +0,0 @@\\n-z"}]},
    "coverage":{},"revisions":[],"children":[],"task":null}
    """
  static let change = HSRChangeReference(system: "cairn", repository: "tessera", change: "512")

  static func publishing(_ verdict: HSRReviewDecision.Verdict, reviewed: [String], revision: String = "3") -> HSRReviewPublishing {
    HSRReviewPublishing(
      review: "0d6c1a2b-0000", reference: change, revision: revision,
      decision: HSRReviewDecision(verdict: verdict, summary: "Sum.", findings: [
        HSRReviewFinding(path: "Sources/A.swift", line: 2, severity: .blocking, text: "Bug."),
        HSRReviewFinding(severity: .advice, text: "Tests."),
      ], reviewedFiles: reviewed),
      sessions: ["Review 1/2: Fix the cache (gpt)"])
  }

  @Test func aRequestBecomesASnapshot() throws {
    let runner = RecordedCommandRunner([(["cairn", "review"], Self.review)])
    let snapshot = try CairnReviewAdapter(runner: runner, ledger: MemoryPublishLedger()).snapshot(of: Self.change)
    #expect(runner.commands.map(\.arguments) == [["cairn", "review", "tessera", "512", "--json"]])
    #expect(snapshot.revision == "3" && snapshot.base == "480" && snapshot.author == "ada")
    #expect(snapshot.files.map(\.status) == [.modified, .added, .deleted])
    #expect(snapshot.files[0].patch == "@@ -1,2 +1,3 @@\n a\n+b\n c")
  }

  @Test func requestedChangesCommentAndApproveOnlyTheCleanFiles() throws {
    let runner = RecordedCommandRunner([(["cairn"], Self.review)])
    let publication = try CairnReviewAdapter(runner: runner, ledger: MemoryPublishLedger())
      .publish(Self.publishing(.requestChanges, reviewed: ["Sources/New.swift", "Old.swift"]))
    let commands = runner.commands.map(\.arguments)
    #expect(commands.count == 4)
    #expect(Array(commands[1].prefix(4)) == ["cairn", "comment", "tessera", "512"])
    #expect(commands[1].suffix(4) == ["--path", "Sources/A.swift", "--line", "2"])
    #expect(commands[1][4].hasPrefix("Harmony review 0d6c1a2b · blocking"))
    #expect(commands[2][4].contains("changes requested") && commands[2][4].contains("the change (advice): Tests."))
    #expect(commands[3] == ["cairn", "approve", "tessera", "512", "--path", "Sources/New.swift", "--path", "Old.swift"])
    #expect(publication.outcome == .published)
    #expect(publication.note == "changes requested: 1 line comments, 2 of 3 files approved")
  }

  @Test func anApprovalApprovesTheWholeRequest() throws {
    let runner = RecordedCommandRunner([(["cairn"], Self.review)])
    _ = try CairnReviewAdapter(runner: runner, ledger: MemoryPublishLedger())
      .publish(Self.publishing(.approve, reviewed: ["Sources/A.swift", "Sources/New.swift", "Old.swift"]))
    #expect(runner.commands.last?.arguments == ["cairn", "approve", "tessera", "512"])
  }

  @Test func requestedChangesNeverApproveTheWholeRequest() throws {
    let runner = RecordedCommandRunner([(["cairn"], Self.review)])
    let publication = try CairnReviewAdapter(runner: runner, ledger: MemoryPublishLedger()).publish(
      Self.publishing(.requestChanges, reviewed: ["Sources/A.swift", "Sources/New.swift", "Old.swift", "Old.swift"]))
    #expect(!runner.commands.contains { $0.arguments[1] == "approve" })
    #expect(publication.note == "changes requested: 1 line comments, 0 of 3 files approved")
  }

  @Test func aRetriedPublishWritesNothingTwice() throws {
    let ledger = MemoryPublishLedger()
    try ledger.record(2, of: "0d6c1a2b-0000")
    let runner = RecordedCommandRunner([(["cairn"], Self.review)])
    _ = try CairnReviewAdapter(runner: runner, ledger: ledger)
      .publish(Self.publishing(.requestChanges, reviewed: ["Old.swift"]))
    #expect(runner.commands.map { $0.arguments[1] } == ["review", "approve"])
  }

  @Test func aNewerRevisionSupersedesTheReview() throws {
    let runner = RecordedCommandRunner([(["cairn"], Self.review)])
    let publication = try CairnReviewAdapter(runner: runner, ledger: MemoryPublishLedger())
      .publish(Self.publishing(.approve, reviewed: [], revision: "2"))
    #expect(publication.outcome == .superseded)
    #expect(runner.commands.count == 1)
  }
}
