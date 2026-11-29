import ArgumentParser
import HarmonyManagement

/// `harmony server device-logs`: the apps' log lines the server received,
/// which harmonyd writes to its journal under `device.<device>`
/// (docs/DATA.md, Device logs). Tunnel agents send none yet.
struct ServerDeviceLogsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "device-logs",
    abstract: "Show the log lines the apps' debug builds sent to the server."
  )

  @Option(help: "Only this device kind's lines: ios or mac.")
  var device: String?

  // `.unconditional`: a value such as `-10min` starts with a dash.
  @Option(parsing: .unconditional, help: "How far back, as journalctl reads it: -10min, -2h, \"2026-11-15 14:00\".")
  var since = "-10min"

  @Option(name: .shortAndLong, help: "At most this many lines, the newest.")
  var lines = 200

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let label = device.map { "device.\($0)" } ?? "device."
    let script = BoxScript.logs(since: since, grep: label, lines: lines)
    let result: BoxOutput
    do {
      result = try await BoxConnection.production().run(script, timeout: .seconds(60))
    } catch BoxError.failed(_, 1, let tail) where tail.isEmpty {
      // grep found nothing: no lines in that time, not a failure.
      result = BoxOutput(status: 0, lines: [])
    }
    try output.print(result.lines) { result.text }
  }
}
