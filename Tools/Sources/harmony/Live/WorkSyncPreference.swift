import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

extension WorkCommand {
  /// Changes the account-wide automatic Work folder sync preference.
  struct SyncPreference: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "auto-sync", abstract: "Show or change automatic Work folder sync.")

    @Argument(help: "on or off; omit to show the current setting.")
    var choice: String?
    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      if let choice, choice != "on" && choice != "off" { throw ValidationError("Choose on or off.") }
      let enabled = try await connection.resolve().connect { connection in
        let current = try await connection.preferences().synced()
        guard let choice else { return current.autoSyncWorkspaces ?? false }
        var save = PreferencesSave(keeping: current, at: Int64(Date().timeIntervalSince1970 * 1000))
        save.autoSyncWorkspaces = choice == "on"
        try await connection.savePreferences(save)
        return choice == "on"
      }
      print("automatic Work sync \(enabled ? "on" : "off")")
    }
  }
}
