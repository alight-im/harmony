import ArgumentParser
import HarmonyManagement

/// `harmony server status`: harmonyd's state, binaries, memory and disk.
struct ServerStatusCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "status", abstract: "Show harmonyd's state on the box (the default).")

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let lines = try await BoxConnection.production().run(.status, timeout: .seconds(30)).lines
    let status = BoxStatus(lines: lines)
    try output.print(status) { status.summary }
    if status.state != "active" { throw ExitCode.failure }
  }
}
