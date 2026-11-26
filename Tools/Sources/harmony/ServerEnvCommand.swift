import ArgumentParser
import Foundation
import HarmonyManagement

/// `harmony server env …`: the box's `/etc/harmony/harmonyd.env`. Values are
/// read from standard input and never printed.
struct ServerEnvCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "env",
    abstract: "List, set or unset harmonyd's variables on the box (values never printed).",
    subcommands: [List.self, Set.self, Unset.self],
    defaultSubcommand: List.self
  )

  struct List: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List the variable names.")

    @OptionGroup var output: OutputOptions

    func run() async throws {
      let names = try await BoxConnection.production().run(.environmentNames, timeout: .seconds(30)).lines
      try output.print(names) { names.joined(separator: "\n") }
    }
  }

  struct Set: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Set a variable to the first line of standard input; restart to apply.")

    @Argument(help: "The variable name, such as HARMONY_OPENROUTER_KEY.")
    var name: String

    func run() async throws {
      guard let value = readLine(strippingNewline: true), !value.isEmpty else {
        throw ValidationError("Give the value on standard input, for example: pbpaste | harmony server env set \(name)")
      }
      try await BoxConnection.production().run(
        try .setEnvironment(name), input: Data((value + "\n").utf8), timeout: .seconds(30))
      Console.standard("set \(name); run `harmony server restart` to apply")
    }
  }

  struct Unset: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Remove a variable; restart to apply.")

    @Argument var name: String

    func run() async throws {
      try await BoxConnection.production().run(try .unsetEnvironment(name), timeout: .seconds(30))
      Console.standard("unset \(name); run `harmony server restart` to apply")
    }
  }
}
