import ArgumentParser
import HarmonyManagement

/// `harmony server deploy`: build harmonyd for Linux, install it on the box,
/// wait until it is healthy, roll back when it is not.
struct ServerDeployCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "deploy",
    abstract: "Build harmonyd (release, Linux), install it on the box, roll back if it does not come up.",
    discussion: "Never run this in the foreground from inside a harmonyd agent run: it restarts harmonyd."
  )

  func run() async throws {
    try await BoxDeployer(workspace: try HarmonyWorkspace.locate(), console: .standard).deploy()
  }
}
