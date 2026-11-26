import ArgumentParser
import Foundation
import HarmonyManagement

/// `harmony server restart`: restarts harmonyd on the box and waits until it
/// is healthy.
struct ServerRestartCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "restart", abstract: "Restart harmonyd on the box and wait until it listens.")

  func run() async throws {
    let started = BoxDeployer.journalTime(Date())
    try await BoxConnection.production.run(.restart, timeout: .seconds(300))
    try await BoxDeployer(workspace: try HarmonyWorkspace.locate(), console: .standard).waitHealthy(since: started)
    Console.standard("harmonyd restarted and listening")
  }
}
