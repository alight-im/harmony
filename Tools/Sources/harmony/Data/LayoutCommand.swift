import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

struct LayoutCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "layout", abstract: "Read or replace this account's More order and pinned tabs.")

  @Option(help: #"Replace both lists, e.g. {"order":["paper","work"],"pins":["work"]}."#)
  var set: String?
  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let desired = try set.map { try JSONDecoder().decode(NavigationLayout.self, from: Data($0.utf8)) }
    let layout = try await connection.resolve().connect { connection in
      let current = try await connection.preferences().synced()
      guard let desired else { return current.navigationLayout ?? NavigationLayout(order: [], pins: []) }
      var save = PreferencesSave(keeping: current, at: Int64(Date().timeIntervalSince1970 * 1000))
      save.navigationLayout = desired
      try await connection.savePreferences(save)
      return desired
    }
    try output.print(layout) { ReadableText.lines(of: layout).joined(separator: "\n") }
  }
}
