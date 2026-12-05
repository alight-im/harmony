#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR
import HSRVersionControlAdapters

// Cairn's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): controls Cairn
// for the `HSRCairn` script module, run as `cairn` host processes in the
// Work folder, and is Cairn's code review adapter (docs/REVIEW.md, Cairn).
HSRVersionControlPlugin.run(
  CairnReviewAdapter(runner: HSRProcessCommandRunner(), ledger: HSRAppDataPublishLedger())
) { request in
  if request.operation == "stats" {
    let input = try HSRWire.decode(HSRCairnStatsRequest.self, from: request.payload)
    let result = try HSRProcess.run("cairn", CairnArguments.statistics(input), readOnly: true)
    return try HSRWire.encode(CairnPages.page(result, operation: "stats", page: input.page))
  }
  let input = try HSRWire.decode(HSRPackageRequest.self, from: request.payload)
  let arguments = try CairnArguments.arguments(for: request.operation, input)
  let result = try HSRProcess.run("cairn", arguments, readOnly: CairnArguments.reads.contains(request.operation))
  return try HSRWire.encode(
    request.operation == "sync" || request.operation == "recentChangesets" ? result : CairnPages.page(result, operation: request.operation, page: input.page ?? 1))
}

/// Long answers (status, diff, changesets) come a page at a time, so a model
/// reads what it needs and asks for more (PLUGIN_ARCHITECTURE.md, Harmony's Apps).
enum CairnPages {
  /// Lines per page.
  static let lines = 40

  static func page(_ result: HSRCommandResult, operation: String, page: Int) -> HSRCommandResult {
    let all = result.output.split(separator: "\n", omittingEmptySubsequences: false)
    let pages = max(1, (all.count + lines - 1) / lines)
    guard pages > 1 else { return result }
    let current = min(max(1, page), pages)
    let shown = all[((current - 1) * lines)..<min(all.count, current * lines)].joined(separator: "\n")
    var footer = "\n[Page \(current) of \(pages), \(all.count) lines"
    footer += current < pages ? ": call HSRCairn.\(operation)(…, page: \(current + 1)) for more]" : "]"
    return HSRCommandResult(exitCode: result.exitCode, output: shown + footer)
  }
}

/// The `cairn` argument arrays of the operations.
enum CairnArguments {
  /// The operations that only read.
  static let reads: Set<String> = ["status", "diff", "changesets", "recentChangesets", "traffic"]

  static func arguments(for operation: String, _ request: HSRPackageRequest) throws -> [String] {
    switch operation {
    case "status", "diff", "sync", "traffic":
      return [operation]
    case "recentChangesets":
      var arguments = ["changesets", try HSRToolName.checked(request.package ?? ""), "--recent"]
      if let cursor = request.product { arguments += ["--after", try HSRToolName.checked(cursor)] }
      return arguments
    case "changesets":
      return ["changesets", try HSRToolName.checked(request.package ?? "")]
    case "review", "approve", "land":
      return [operation, try HSRToolName.checked(request.package ?? ""), try HSRToolName.checked(request.product ?? "")]
    case "push":
      guard let title = request.product, !title.isEmpty else { throw HSRToolError.missingTitle }
      var arguments = ["push"]
      if let changeset = request.package { arguments += ["--to", try HSRToolName.checked(changeset)] }
      else { arguments.append("--new") }
      for path in request.arguments ?? [] {
        guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
          throw HSRToolError.pathOutsideWork(path)
        }
        arguments += ["--path", path]
      }
      return arguments + ["-m", title]
    default:
      throw HSRToolError.unsupported(app: "Cairn", operation: operation)
    }
  }

  static func statistics(_ request: HSRCairnStatsRequest) throws -> [String] {
    var arguments = ["stats", try HSRToolName.checked(request.workspace)]
    if let language = request.language { arguments += ["--lang", language] }
    if !request.includeBlank { arguments.append("--no-blank") }
    if !request.includeComments { arguments.append("--no-comments") }
    if let sequence = request.sequence { arguments += ["--at", String(sequence)] }
    if let changeset = request.changeset { arguments += ["--request", String(changeset)] }
    if let revision = request.revision { arguments += ["--revision", String(revision)] }
    if let path = request.path { arguments += ["--", path] }
    return arguments
  }
}
