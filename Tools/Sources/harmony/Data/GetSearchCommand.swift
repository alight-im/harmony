import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get search <words>`: the messages holding every word, newest first.
struct GetSearchCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "search", abstract: "Find messages holding every word.")

  @Argument(help: "The words to find.")
  var words: [String]

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let text = words.joined(separator: " ")
    let results = try await connection.resolve().connect { try await $0.search(text).synced() }
    try output.print(results) {
      results.hits.map { hit in
        "\(hit.conversation)  \(hit.message)  \(hit.created.timestampText)  \(hit.kind.rawValue)  \(hit.title)\n  \(hit.snippet)"
      }.joined(separator: "\n")
    }
  }
}
