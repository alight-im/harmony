import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony hooks …`: the public hooks other Alight services called for the
/// account, and asking for a review the way a hook does (docs/HOOKS.md,
/// Control; docs/CLI.md).
struct HooksCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "hooks",
    abstract: "Read the hooks other Alight services called for the account, or ask for a review like one.",
    subcommands: [List.self, Show.self, Review.self]
  )

  /// `harmony hooks list`: the newest 50, newest first.
  struct List: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List the account's newest hooks, newest first.")

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let hooks = try await connection.resolve().connect(timeout: .seconds(30)) { try await $0.hooks().synced() }
      try output.print(hooks) {
        hooks.isEmpty ? "(no hooks)" : hooks.map(\.line).joined(separator: "\n")
      }
    }
  }

  /// `harmony hooks show <hook>`: one hook and the review it started.
  struct Show: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show one hook and the review it started.")

    @Argument(help: "The hook's key, such as cairn:tessera:1457:3.")
    var hook: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let (found, review) = try await connection.resolve().connect(timeout: .seconds(30)) { connection in
        let found = try await connection.hooks().synced().first { $0.hook == hook }
        var review: CodeReviewRecord? = nil
        if let found { review = try await connection.codeReview(found.review).synced() }
        return (found, review)
      }
      guard let found else { throw ValidationError("No hook \(hook) among the account's newest 50.") }
      try output.print(found) {
        var lines = [found.line]
        if let review {
          lines.append("  review \(review.review)  \(review.state.rawValue)  \(review.reference.label)  revision \(review.revision ?? "-")")
          if let failure = review.failure { lines.append("  failed: \(failure)") }
          if let decision = review.decision { lines.append("  decision: \(decision.verdict.rawValue): \(decision.summary)") }
        }
        return lines.joined(separator: "\n")
      }
    }
  }

  /// `harmony hooks review <system> <repository> <change>`: asks for a
  /// review as the signed-in person, who needs no delegation.
  struct Review: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Ask for a review of a change as the signed-in person.")

    @Argument(help: "The version control system, such as cairn.") var system: String
    @Argument(help: "The repository, such as tessera.") var repository: String
    @Argument(help: "The change, such as 1457.") var change: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let request = ReviewRequest(
        review: UUID().uuidString.lowercased(),
        reference: ChangeReference(system: system, repository: repository, change: change),
        at: Int64((Date().timeIntervalSince1970 * 1_000).rounded()))
      let review = try await connection.resolve().connect(timeout: .seconds(30)) { try await $0.requestReview(request) }
      try output.print(review) { "review \(review)" }
    }
  }
}

extension HookSummary {
  /// The hook's key, time, caller, kind, organization and seat, and review.
  var line: String {
    let organization = organization.map { "  \($0)/\(seat ?? "-")" } ?? ""
    return "\(hook)  \(at.timestampText)  \(actor) \(kind)\(organization)  review \(review)"
  }
}
