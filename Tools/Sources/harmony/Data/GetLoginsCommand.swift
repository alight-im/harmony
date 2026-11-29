import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get logins`: the linked model logins in rotation order, with
/// their usage windows; the query never carries their tokens.
struct GetLoginsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "logins", abstract: "List linked model logins and their usage (no tokens).")

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let logins = try await connection.resolve().connect { try await $0.modelLogins().synced() }
    try output.print(logins) {
      logins.map { login in
        let limited = login.limited.map { "  limited until \($0.timestampText)" } ?? ""
        let windows = (login.windows ?? []).map { "\n" + ReadableText.lines(of: $0, indent: "    ").joined(separator: "\n") }
        return "\(login.order)  \(login.login)  \(login.provider.rawValue)  \(login.email)\(limited)" + windows.joined()
      }.joined(separator: "\n")
    }
  }
}
