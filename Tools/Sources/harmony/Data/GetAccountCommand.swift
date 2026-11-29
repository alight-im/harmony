import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get account`: plan, entitlements, usage windows and spend.
struct GetAccountCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "account", abstract: "Show the plan, entitlements, windows and spend.")

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let standing = try await connection.resolve().connect { try await $0.account().synced() }
    try output.print(standing) { ReadableText.lines(of: standing).joined(separator: "\n") }
  }
}
