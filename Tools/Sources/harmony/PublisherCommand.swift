import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony publisher rename <publisher> <name>`: the name every App of a
/// publisher shows (docs/DATA.md, Publishers). Its members and the server's
/// owner may rename it.
struct PublisherCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "publisher",
    abstract: "Rename an App publisher, for every App it publishes.",
    subcommands: [Rename.self]
  )

  struct Rename: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Give a publisher the name its Apps show.")

    @Argument(help: "The publisher's id, such as harmony.")
    var publisher: String

    @Argument(help: "Its new name.")
    var name: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let rename = PublisherRename(publisher: publisher, name: name, at: millisecondsNow())
      try await connection.resolve().connect { connection in try await connection.renamePublisher(rename) }
      try output.print(["publisher": publisher, "name": name]) { "\(publisher) is now \(name)" }
    }
  }
}
