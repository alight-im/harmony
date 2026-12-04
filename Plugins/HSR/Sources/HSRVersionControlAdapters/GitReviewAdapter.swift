#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HSRText
import HarmonyHSR

/// Plain git's code review adapter (docs/REVIEW.md, Git): a change is a
/// branch of a repository in the Work folder, reviewed against its merge
/// base with `origin/HEAD` (else `main`), and the decision is a git note on
/// the reviewed commit in `refs/notes/harmony-review`.
public struct GitReviewAdapter: HSRVersionControlAdapter {
  /// The notes ref decisions are written to.
  public static let notesRef = "harmony-review"

  private let runner: any VersionControlCommandRunner

  public init(runner: any VersionControlCommandRunner) {
    self.runner = runner
  }

  public func snapshot(of change: HSRChangeReference) throws -> HSRChangeSnapshot {
    let folder = try Self.folder(change)
    let head = try commit(change.change, in: folder)
    let base = try baseBranch(in: folder)
    let mergeBase = try line("git", ["merge-base", base, head], in: folder)
    let log = try runner.output("git", ["log", "-1", "--format=%s%x00%b%x00%an", head], in: folder)
    let parts = log.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
    let diff = try runner.output(
      "git", ["diff", "--no-color", "--no-ext-diff", "-M", mergeBase, head], in: folder)
    return HSRChangeSnapshot(
      reference: change, revision: head, title: parts.first ?? change.change,
      description: parts.count > 1 ? parts[1].trimmingWhitespaceAndNewlines() : "",
      author: parts.count > 2 ? parts[2].trimmingWhitespaceAndNewlines() : "",
      base: "\(base) at \(mergeBase.prefix(12))", files: GitDiffParser.files(in: diff))
  }

  public func publish(_ publishing: HSRReviewPublishing) throws -> HSRReviewPublication {
    let change = publishing.reference
    let folder = try Self.folder(change)
    let head = try commit(change.change, in: folder)
    guard head == publishing.revision else {
      return HSRReviewPublication(
        outcome: .superseded,
        note: "\(change.change) is at \(head.prefix(12)), past the reviewed \(publishing.revision.prefix(12)).")
    }
    var note = ReviewDecisionText.decision(publishing, inlined: [])
    if !publishing.decision.reviewedFiles.isEmpty {
      note += "\n\nReviewed files:\n" + publishing.decision.reviewedFiles.map { "- \($0)" }.joined(separator: "\n")
    }
    // `-f` replaces the note, so a retried publish writes the same note again.
    _ = try runner.output(
      "git", ["notes", "--ref", Self.notesRef, "add", "-f", "-F", "-", head], in: folder, input: Data(note.utf8))
    return HSRReviewPublication(
      outcome: .published,
      note: "note on \(head.prefix(12)) in refs/notes/\(Self.notesRef); read it with git notes --ref \(Self.notesRef) show \(head.prefix(12))")
  }

  /// The repository's folder inside the Work folder; nil for the folder itself.
  private static func folder(_ change: HSRChangeReference) throws -> String? {
    let path = change.repository
    guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
      throw VersionControlAdapterError.unsupportedChange("A git repository is a folder inside the Work folder, not \(path).")
    }
    return path == "." || path.isEmpty ? nil : path
  }

  private func commit(_ branch: String, in folder: String?) throws -> String {
    guard !branch.hasPrefix("-") else {
      throw VersionControlAdapterError.unsupportedChange("A git change is a branch, not \(branch).")
    }
    return try line("git", ["rev-parse", "--verify", "\(branch)^{commit}"], in: folder)
  }

  /// `origin/HEAD`'s branch, else `main`.
  private func baseBranch(in folder: String?) throws -> String {
    let result = try runner.run("git", ["rev-parse", "--abbrev-ref", "origin/HEAD"], in: folder, input: nil)
    let name = result.output.trimmingWhitespaceAndNewlines()
    return result.succeeded && !name.isEmpty ? name : "main"
  }

  private func line(_ executable: String, _ arguments: [String], in folder: String?) throws -> String {
    try runner.output(executable, arguments, in: folder).trimmingWhitespaceAndNewlines()
  }
}
