import ArgumentParser
import HarmonyManagement

/// `harmony server health`: whether harmonyd is active and listening, and how
/// many errors it logged.
struct ServerHealthCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "health", abstract: "Check harmonyd is active and listening; count errors it logged.")

  // `.unconditional`: a value such as `-10min` starts with a dash.
  @Option(parsing: .unconditional, help: "The period errors are counted over, as journalctl reads it.")
  var since = "-10min"

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let lines = try await BoxConnection.production().run(.health(since: since), timeout: .seconds(30)).lines
    var values: [String: String] = [:]
    for line in lines {
      let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
      if parts.count == 2 { values[parts[0]] = parts[1] }
    }
    try output.print(values) {
      "harmonyd \(values["active"] ?? "?"); errors since \(since): \(values["errors"] ?? "?")"
    }
    if values["active"] != "active" { throw ExitCode.failure }
  }
}
