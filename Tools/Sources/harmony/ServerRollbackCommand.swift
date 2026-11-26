import ArgumentParser
import Foundation
import HarmonyManagement

/// `harmony server rollback`: puts back the harmonyd the last deploy
/// replaced.
struct ServerRollbackCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "rollback", abstract: "Restore the harmonyd the last deploy replaced, and restart.")

  func run() async throws {
    let started = BoxDeployer.journalTime(Date())
    try await BoxConnection.production.run(.rollback, timeout: .seconds(300))
    try await BoxDeployer(workspace: try HarmonyWorkspace.locate(), console: .standard).waitHealthy(since: started)
    Console.standard("rolled back; harmonyd listening")
  }
}
