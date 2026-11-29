import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get pages`: the pages, in their order.
struct GetPagesCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "pages", abstract: "List pages in their order.")

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let pages = try await connection.resolve().connect { try await $0.pages().synced() }
    try output.print(pages) {
      pages.map { page in
        "\(page.page)  v\(page.version)  \(page.blocks.count) blocks  \(page.updated.timestampText)  \(page.title)"
          + (page.parent.map { "  under \($0)" } ?? "")
      }.joined(separator: "\n")
    }
  }
}
