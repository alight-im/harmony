import ArgumentParser
import HarmonyManagement

/// `harmony server stop`: stops harmonyd on the box.
struct ServerStopCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "stop", abstract: "Stop harmonyd on the box (everyone loses Harmony until it starts).")

  func run() async throws {
    try await BoxConnection.production().run(.stop, timeout: .seconds(300))
    Console.standard("harmonyd stopped")
  }
}
