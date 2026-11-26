import ArgumentParser
import HarmonyManagement

/// `harmony build`: rebuilds targets without restarting or installing.
struct BuildCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "build", abstract: "Rebuild server, mac, catalyst and/or ios (all when none is named).")

  @Argument(help: "Targets: server, mac, catalyst, ios.")
  var targets: [BuildTarget] = []

  @Flag(help: "Build optimized, in the release configuration, instead of debug.")
  var release = false

  func run() async throws {
    try await HarmonyTool().deployer(configuration: release ? .release : .debug).build(targets)
  }
}
