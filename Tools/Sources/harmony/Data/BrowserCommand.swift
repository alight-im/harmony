import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// Drives the open browser through its account connection, including an interactive session.
struct BrowserCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "browser",
    abstract: "Control an open Harmony browser window. Use the window ID in Settings > General.")

  @Argument(help: "The running browser's window ID.") var window: String
  @Argument(parsing: .remaining, help: "status, profiles, profile ID, new-profile NAME, spaces, space ID, edit-space NAME [ICON], move-space left|right, folders, new-folder NAME [PARENT], tabs, open URL, select ID, navigate ID URL, back ID, forward ID, reload ID, close ID, pin ID [FOLDER], favorite ID, today ID, archive, restore KEY, retention HOURS, new-space NAME, signin ID, eval ID EXPRESSION, or repl ID.")
  var arguments: [String]
  @OptionGroup var connection: AccountConnectionOptions

  func run() async throws {
    let window = window
    let command = arguments
    try await connection.resolve().connect(timeout: nil) { connection in
      if command.first == "repl" {
        guard command.count == 2 else { throw ValidationError("Give the tab ID to attach to.") }
        while let line = readLine(), line != ".exit" {
          guard !line.isEmpty else { continue }
          do {
            print(try await connection.browser(window: window, arguments: ["eval", command[1], line]))
          } catch let refusal as BrowserFailure {
            print(refusal.message)
          }
        }
      } else {
        print(try await connection.browser(window: window, arguments: command))
      }
    }
  }
}
