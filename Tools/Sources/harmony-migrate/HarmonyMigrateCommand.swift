import ArgumentParser
import Foundation
import HarmonyMigration

/// `harmony-migrate`: brings a V1 `.harmony` directory into a V2 database and file store, or verifies that it did.
@main
struct HarmonyMigrateCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "harmony-migrate",
    abstract: "Migrate a Harmony V1 store (the C++ core's .kten logs) into the V2 database and file store.",
    discussion: """
      Reads --source read-only and never changes it. Re-running imports again over the same keys and \
      leaves already-copied blobs alone. With --verify nothing is written: the source is read again and \
      every row and blob is compared with the V2 side.
      """
  )

  @Option(help: "The V1 data directory, such as /home/ubuntu/.harmony (holds store/ and users/).")
  var source: String

  @Option(help: "The Clerk user id that owns source/store (HARMONY_OWNER in V1's server.env).")
  var owner: String

  @Option(help: "The V2 KwiftDB data directory to write (use a new directory).")
  var data: String

  @Option(help: "The V2 file store root to write.")
  var files: String

  @Flag(help: "Verify an earlier import instead of importing: compare counts, every row, every blob's size and a sample of blob bytes.")
  var verify = false

  @Option(help: "With --verify: compare the bytes of one blob in this many; 1 compares them all.")
  var deepEvery = 50

  @Option(help: "Also write the full report (every skipped and damaged record) to this file.")
  var report: String?

  func run() async throws {
    let options = MigrationOptions(
      source: URL(fileURLWithPath: source, isDirectory: true),
      owner: owner,
      dataDirectory: URL(fileURLWithPath: data, isDirectory: true),
      filesDirectory: URL(fileURLWithPath: files, isDirectory: true),
      deepEvery: deepEvery
    )
    let collected = MigrationReport()
    do {
      if verify { try await Migrator.verify(options, report: collected) } else { try await Migrator.importStores(options, report: collected) }
    } catch {
      try await finish(collected, failure: "\(error)")
      throw ExitCode.failure
    }
    try await finish(collected, failure: nil)
  }

  private func finish(_ collected: MigrationReport, failure: String?) async throws {
    let summary = await collected.summary()
    var text = "\(verify ? "Verification" : "Import") of \(source)\n\(summary.text)\n"
    if let failure { text += "FAILED: \(failure)\n" }
    if let report {
      try text.write(to: URL(fileURLWithPath: report), atomically: true, encoding: .utf8)
    }
    print(Self.terminalText(summary, failure: failure, reportPath: report))
    if verify, summary.hasMismatch { throw ExitCode.failure }
  }

  /// The summary for a terminal: all counts, but only the first lines of issues (the report file has every one).
  private static func terminalText(_ summary: MigrationSummary, failure: String?, reportPath: String?) -> String {
    var lines = ["Counts:"]
    for (name, value) in summary.counts.sorted(by: { $0.key < $1.key }) { lines.append("  \(name): \(value)") }
    let tally = Dictionary(grouping: summary.issues, by: \.severity).mapValues(\.count)
    lines.append("Issues: \(tally[.mismatch] ?? 0) mismatch, \(tally[.skipped] ?? 0) skipped, \(tally[.warning] ?? 0) warning")
    for issue in summary.issues.prefix(40) { lines.append("  \(issue)") }
    if summary.issues.count > 40 { lines.append("  … \(summary.issues.count - 40) more\(reportPath.map { " (all in \($0))" } ?? "; pass --report to keep them all")") }
    if let failure { lines.append("FAILED: \(failure)") }
    return lines.joined(separator: "\n")
  }
}
