import ArgumentParser
import HarmonyManagement

/// `harmony install`: rebuilds, then installs the apps on this computer (and
/// restarts a local harmonyd for `server`). The box is deployed with
/// `harmony server deploy`.
struct InstallCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "install",
    abstract: "Rebuild and install the apps here (all when none is named); `server` restarts the local harmonyd.",
    discussion: "Never install `server` in the foreground from inside a harmonyd agent run."
  )

  @Argument(help: "Targets: server, mac, catalyst, ios.")
  var targets: [BuildTarget] = []

  @Flag(help: "Build optimized, in the release configuration, instead of debug.")
  var release = false

  func run() async throws {
    try await HarmonyTool().deployer(configuration: release ? .release : .debug).deploy(targets)
  }
}
