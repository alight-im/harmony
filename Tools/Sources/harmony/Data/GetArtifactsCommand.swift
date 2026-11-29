import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get artifacts`: the artifacts, most recently updated first.
struct GetArtifactsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "artifacts", abstract: "List artifacts, newest first.")

  @Flag(help: "Print each artifact's content too.")
  var content = false

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let artifacts = try await connection.resolve().connect { try await $0.artifacts().synced() }
    try output.print(artifacts) {
      artifacts.map { artifact in
        let line = "\(artifact.artifact)  \(artifact.type.rawValue)  \(artifact.updated.timestampText)  \(artifact.title)"
          + (artifact.conversation.map { "  conversation \($0)" } ?? "")
        return content ? "\(line)\n\(artifact.content)\n" : line
      }.joined(separator: "\n")
    }
  }
}
