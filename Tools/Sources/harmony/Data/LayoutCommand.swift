import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony layout`: reads this account's More order and pinned tabs, or
/// replaces both with `--set`, each list given one tab per `--order` or
/// `--pin`.
struct LayoutCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "layout", abstract: "Read or replace this account's More order and pinned tabs.")

  @Flag(help: "Replace both lists with the tabs given by --order and --pin; a list given no tabs becomes empty.")
  var set = false
  @Option(help: "With --set: a More destination, in order; repeat for each, e.g. --order paper --order work.")
  var order: [String] = []
  @Option(help: "With --set: a pinned tab, in order; repeat for each, e.g. --pin work.")
  var pin: [String] = []
  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func validate() throws {
    if !set, !order.isEmpty || !pin.isEmpty {
      throw ValidationError("--order and --pin replace the layout only with --set.")
    }
  }

  func run() async throws {
    let desired = set ? NavigationLayout(order: order, pins: pin) : nil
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
