import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony memory page show|save|delete`: reads and edits the account's
/// memory pages as the apps' Memory screen does (docs/CLI.md, Data). The
/// whole memory is `harmony get memory`.
struct MemoryCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "memory",
    abstract: "Read and edit the account's memory pages (`harmony get memory` lists them).",
    subcommands: [Page.self]
  )

  /// `harmony memory page …`.
  struct Page: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "page",
      abstract: "Show, replace or delete one memory page.",
      subcommands: [Show.self, Save.self, Delete.self]
    )
  }

  /// `harmony memory page show <page>`: the page's title, summary and
  /// whole content.
  struct Show: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "show", abstract: "Print a memory page whole: title, summary and content.")

    @Argument(help: "The page's id, or the start of one.")
    var page: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let wanted = page
      let found = try await connection.resolve().connect { connection in
        try MemoryPageMatch.find(wanted, in: try await connection.memoryPages().synced())
      }
      try output.print(found) {
        let kind = found.isWork ? "  work" : ""
        return """
          \(found.page)\(kind)  updated \(found.updated.timestampText)
          # \(found.title)
          \(found.summary)

          \(found.content)
          """
      }
    }
  }

  /// `harmony memory page save <page>`: replaces the page's content, as a
  /// person's edit in the apps (`harmony-memory-page-save`).
  struct Save: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "save",
      abstract: "Replace a memory page's content (Markdown without its title) from a file or standard input."
    )

    @Argument(help: "The page's id, or the start of one.")
    var page: String

    @Option(help: "The new content's Markdown file; standard input without it.")
    var file: String?

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let content = try readContent()
      guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw ValidationError("the new content is empty; delete the page with `harmony memory page delete` instead")
      }
      let wanted = page
      let saved = try await connection.resolve().connect { connection in
        let found = try MemoryPageMatch.find(wanted, in: try await connection.memoryPages().synced())
        try await connection.saveMemoryPage(MemoryPageSave(page: found.page, content: content, at: millisecondsNow()))
        return found.page
      }
      try output.print(["page": saved, "saved": "true"]) { "saved \(saved)" }
    }

    private func readContent() throws -> String {
      if let file { return try String(contentsOf: URL(filePath: file), encoding: .utf8) }
      return String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    }
  }

  /// `harmony memory page delete <page>` (`harmony-memory-page-delete`).
  struct Delete: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "delete", abstract: "Delete a memory page.")

    @Argument(help: "The page's id (whole: a deletion takes no prefix).")
    var page: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let wanted = page
      try await connection.resolve().connect { connection in
        let pages = try await connection.memoryPages().synced()
        guard pages.contains(where: { $0.page == wanted }) else { throw MemoryPageMatch.Failure.noPage(wanted) }
        try await connection.deleteMemoryPage(MemoryPageTarget(page: wanted, at: millisecondsNow()))
      }
      try output.print(["page": wanted, "deleted": "true"]) { "deleted \(wanted)" }
    }
  }
}

/// Finds the memory page a command names: its exact id, or the one page
/// whose id starts with it.
enum MemoryPageMatch {
  static func find(_ wanted: String, in pages: [MemoryPageRecord]) throws -> MemoryPageRecord {
    if let exact = pages.first(where: { $0.page == wanted }) { return exact }
    let matches = pages.filter { $0.page.hasPrefix(wanted) }
    guard let match = matches.first else { throw Failure.noPage(wanted) }
    guard matches.count == 1 else { throw Failure.ambiguous(wanted, matches.map(\.page)) }
    return match
  }

  /// A page the command cannot pick.
  enum Failure: Error, CustomStringConvertible {
    case noPage(String)
    case ambiguous(String, [String])

    var description: String {
      switch self {
      case .noPage(let page): "no memory page has the id \(page)"
      case .ambiguous(let page, let matches): "\(page) starts several pages' ids: \(matches.joined(separator: ", "))"
      }
    }
  }
}
