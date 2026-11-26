import ArgumentParser
import HarmonyManagement

/// `harmony server logs`: the box's harmonyd journal.
struct ServerLogsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "logs", abstract: "Show harmonyd's journal on the box.")

  // `.unconditional`: a value such as `-10min` starts with a dash.
  @Option(parsing: .unconditional, help: "How far back, as journalctl reads it: -10min, -2h, \"2026-11-15 14:00\".")
  var since = "-10min"

  @Option(help: "Only lines holding this text (case-insensitive, not a pattern).")
  var grep: String?

  @Option(name: .shortAndLong, help: "At most this many lines, the newest.")
  var lines = 200

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let script = BoxScript.logs(since: since, grep: grep, lines: lines)
    let result: BoxOutput
    do {
      result = try await BoxConnection.production().run(script, timeout: .seconds(60))
    } catch BoxError.failed(_, 1, let tail) where grep != nil && tail.isEmpty {
      // grep found nothing: an empty answer, not a failure.
      result = BoxOutput(status: 0, lines: [])
    }
    try output.print(result.lines) { result.text }
  }
}
