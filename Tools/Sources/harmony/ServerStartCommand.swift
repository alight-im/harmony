import ArgumentParser
import Foundation
import HarmonyManagement

/// `harmony server start`: starts harmonyd on the box and waits until it
/// listens.
struct ServerStartCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "start", abstract: "Start harmonyd on the box and wait until it listens.")

  func run() async throws {
    let started = BoxDeployer.journalTime(Date())
    try await BoxConnection.production.run(.start, timeout: .seconds(120))
    try await BoxDeployer(workspace: try HarmonyWorkspace.locate(), console: .standard).waitHealthy(since: started)
    Console.standard("harmonyd started and listening")
  }
}
