import Foundation
import HarmonyHSR
@testable import HSRVersionControlAdapters
import Testing

/// The git-format diff reader, and the GitHub and Git adapters
/// (docs/REVIEW.md, GitHub, Git).
@Suite("Git and GitHub review adapters")
struct GitReviewAdapterTests {
  static let diff = """
    diff --git a/Sources/A.swift b/Sources/A.swift
    index 1..2 100644
    --- a/Sources/A.swift
    +++ b/Sources/A.swift
    @@ -10,3 +10,4 @@ struct A {
     a
    +b
     c
     d
    diff --git a/New.swift b/New.swift
    new file mode 100644
    --- /dev/null
    +++ b/New.swift
    @@ -0,0 +1 @@
    +x
    diff --git a/Old name.swift b/New name.swift
    similarity index 90%
    rename from Old name.swift
    rename to New name.swift
    diff --git a/logo.png b/logo.png
    deleted file mode 100644
    Binary files a/logo.png and /dev/null differ

    """

  @Test func aDiffSplitsIntoFiles() {
    let files = GitDiffParser.files(in: Self.diff)
    #expect(files.map(\.path) == ["Sources/A.swift", "New.swift", "New name.swift", "logo.png"])
    #expect(files.map(\.status) == [.modified, .added, .renamed, .deleted])
    #expect(files[2].previousPath == "Old name.swift")
    #expect(files[0].patch == "@@ -10,3 +10,4 @@ struct A {\n a\n+b\n c\n d")
    #expect(files[3].patch == nil)
    #expect(GitDiffParser.commentableLines(in: files[0].patch ?? "") == [10, 11, 12, 13])
  }

  @Test func gitHubPostsOneReviewAndCommentsOnlyOnDiffLines() throws {
    let pull = """
      {"id":"PR_1","number":7,"title":"T","body":"B","author":{"login":"ada"},"headRefOid":"abc",
      "baseRefName":"main","url":"https://github.com/o/r/pull/7"}
      """
    let runner = RecordedCommandRunner([
      (["gh", "pr", "view"], pull), (["gh", "pr", "diff"], Self.diff), (["gh", "api", "user"], "bob\n"),
      (["gh", "api"], "{}"),
    ])
    let publishing = HSRReviewPublishing(
      review: "r1", reference: HSRChangeReference(system: "github", repository: "o/r", change: "7"), revision: "abc",
      decision: HSRReviewDecision(verdict: .requestChanges, summary: "S", findings: [
        HSRReviewFinding(path: "Sources/A.swift", line: 11, severity: .blocking, text: "Bug"),
        HSRReviewFinding(path: "Sources/A.swift", line: 400, severity: .advice, text: "Far away"),
      ], reviewedFiles: ["New.swift"]),
      sessions: [])
    let publication = try GitHubReviewAdapter(runner: runner, ledger: MemoryPublishLedger()).publish(publishing)
    let post = try #require(runner.commands.first { $0.arguments.contains("--input") })
    let body = try #require(post.input)
    #expect(body.contains("\"event\":\"REQUEST_CHANGES\""))
    #expect(body.contains("\"line\":11") && !body.contains("\"line\":400"))
    #expect(body.contains("Far away"))
    #expect(runner.commands.contains { $0.arguments.contains("path=New.swift") })
    #expect(publication.note == "changes requested: 1 line comments, 1 files viewed")
  }

  @Test func gitWritesTheDecisionAsANote() throws {
    let runner = RecordedCommandRunner([(["git", "rev-parse", "--verify"], "abc123\n"), (["git", "notes"], "")])
    let publishing = HSRReviewPublishing(
      review: "r1", reference: HSRChangeReference(system: "git", repository: ".", change: "feature"),
      revision: "abc123",
      decision: HSRReviewDecision(verdict: .approve, summary: "Fine.", findings: [], reviewedFiles: ["A.swift"]),
      sessions: [])
    let publication = try GitReviewAdapter(runner: runner).publish(publishing)
    let note = try #require(runner.commands.last)
    #expect(note.arguments == ["git", "notes", "--ref", "harmony-review", "add", "-f", "-F", "-", "abc123"])
    #expect(note.directory == nil)
    #expect(note.input?.contains("Harmony review r1: approved") == true && note.input?.contains("- A.swift") == true)
    #expect(publication.outcome == .published)
  }
}
