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
    abstract: "Rename an App publisher, or change the accounts that may publish as it.",
    subcommands: [Rename.self, Members.self]
  )

  /// `harmony publisher members <publisher> [--add <account>]… [--remove
  /// <account>]… [--add-me]`: the accounts that may publish Apps as the
  /// publisher and rename it.
  struct Members: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Add or remove accounts of a publisher's members, who may publish Apps as it.")

    @Argument(help: "The publisher's id, such as harmony.")
    var publisher: String

    @Option(help: "An account id to add.")
    var add: [String] = []

    @Option(help: "An account id to remove.")
    var remove: [String] = []

    @Flag(help: "Add the signed-in account.")
    var addMe = false

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let publisher = publisher
      let (added, removed, addMe) = (add, remove, addMe)
      let accounts = try await connection.resolve().connect { connection in
        var add = added
        if addMe {
          guard let me = try await connection.account().synced().owner else { throw ValidationError("The server did not say which account this is.") }
          add.append(me)
        }
        try await connection.changePublisherMembers(
          PublisherMembers(publisher: publisher, add: add, remove: removed, at: millisecondsNow()))
        return add
      }
      try output.print(["publisher": publisher, "added": accounts.joined(separator: ","), "removed": removed.joined(separator: ",")]) {
        "\(publisher): added \(accounts.isEmpty ? "nobody" : accounts.joined(separator: ", ")), removed \(removed.isEmpty ? "nobody" : removed.joined(separator: ", "))"
      }
    }
  }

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
