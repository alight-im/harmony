import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get preferences`: the account's preferences, or the defaults.
struct GetPreferencesCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "preferences", abstract: "Show the preferences.")

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let preferences = try await connection.resolve().connect { try await $0.preferences().synced() }
    try output.print(preferences) { ReadableText.lines(of: preferences).joined(separator: "\n") }
  }
}
