import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get memory`: the memory profile document, the memory pages and
/// the facts kept about the account.
struct GetMemoryCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "memory", abstract: "Show the memory profile, pages and facts.")

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  /// Everything memory holds, as `--json` prints it.
  struct Memory: Encodable, Sendable {
    var document: MemoryDocumentRecord?
    var pages: [MemoryPageRecord]
    var facts: [MemoryRecord]
  }

  func run() async throws {
    let memory = try await connection.resolve().connect { connection in
      async let document = connection.memoryDocument().synced()
      async let pages = connection.memoryPages().synced()
      async let facts = connection.memories().synced()
      return try await Memory(document: document, pages: pages, facts: facts)
    }
    try output.print(memory) {
      var lines = ["profile (v\(memory.document?.version ?? 0)):", memory.document?.document ?? "(none)"]
      if let work = memory.document?.work { lines += ["", "work profile:", work] }
      lines += ["", "pages:"] + memory.pages.map { "  \($0.page)  \($0.isWork ? "work  " : "")\($0.title): \($0.summary)" }
      lines += ["", "facts:"] + memory.facts.map { "  \($0.memory)  \($0.created.timestampText)  \($0.text)" }
      return lines.joined(separator: "\n")
    }
  }
}
