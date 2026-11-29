import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyManagement

/// `harmony app …`: Apps the server offers (PLUGIN_ARCHITECTURE.md, The
/// Plugins page), and the signed-in account's own, which it can add from the
/// catalog, enable, disable, roll to a kept version and remove as the apps do.
struct AppCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "app",
    abstract: "Publish Apps on the box, and add, enable, disable or remove the account's Apps.",
    subcommands: [
      Publish.self, Unpublish.self, Add.self, Enable.self, Disable.self, Current.self, Remove.self,
    ]
  )

  /// Makes one of the account's App changes, as the apps make it.
  enum Change {
    static func apply(
      _ change: AppChange, connection: AccountConnectionOptions, output: OutputOptions, done: String,
      _ perform: @escaping @Sendable (HarmonyConnection, AppChange) async throws -> Void
    ) async throws {
      try await connection.resolve().connect { connection in try await perform(connection, change) }
      try output.print(["app": change.app, "done": done]) { "\(change.app): \(done)" }
    }
  }

  struct Add: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Add a catalog App to the account, enabled: its computers install it.")

    @Argument(help: "The App's id, such as harmony-server.")
    var app: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      try await Change.apply(AppChange(app: app, at: millisecondsNow()), connection: connection, output: output, done: "added") {
        try await $0.addApp($1)
      }
    }
  }

  struct Enable: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Enable one of the account's Apps.")

    @Argument(help: "The App's id.")
    var app: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      try await Change.apply(
        AppChange(app: app, enabled: true, at: millisecondsNow()), connection: connection, output: output, done: "enabled"
      ) { try await $0.enableApp($1) }
    }
  }

  struct Disable: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Disable one of the account's Apps: its computers uninstall it.")

    @Argument(help: "The App's id.")
    var app: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      try await Change.apply(
        AppChange(app: app, enabled: false, at: millisecondsNow()), connection: connection, output: output, done: "disabled"
      ) { try await $0.enableApp($1) }
    }
  }

  struct Current: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Make a kept version of one of the account's Apps current.")

    @Argument(help: "The App's id.")
    var app: String

    @Argument(help: "The kept version, such as 26.11.4.")
    var version: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      try await Change.apply(
        AppChange(app: app, version: version, at: millisecondsNow()), connection: connection, output: output,
        done: "now at \(version)"
      ) { try await $0.setAppVersion($1) }
    }
  }

  struct Remove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Remove an App from the account.")

    @Argument(help: "The App's id.")
    var app: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      try await Change.apply(AppChange(app: app, at: millisecondsNow()), connection: connection, output: output, done: "removed") {
        try await $0.removeApp($1)
      }
    }
  }

  struct Publish: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Publish an App's .hsr: the catalog lists it; --built-in gives it to every account.")

    @Argument(help: "The App's .hsr file.")
    var file: String

    @Flag(help: "Give it to every account, enabled the first time.")
    var builtIn = false

    @Option(help: "The one Apps page section to show it in: popular or new.")
    var section: String?

    @Option(help: "The publisher to publish as, one the signed-in account is a member of; its only one when omitted.")
    var publisher: String?

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      var sections: [AppCatalogRecord.Section] = []
      if let name = section {
        guard let chosen = AppCatalogRecord.Section(rawValue: name) else {
          throw ValidationError("Unknown section \(name); use popular or new.")
        }
        sections = [chosen]
      }
      // The account as the server knows this sign-in, never a name typed here.
      guard let account = try await connection.resolve().connect({ try await $0.account().synced() }).owner else {
        throw ValidationError("The server did not say which account this is.")
      }
      try await AppPublisher(console: .standard).publish(
        URL(filePath: file), builtIn: builtIn, sections: sections, publisher: publisher, publishedBy: account)
    }
  }

  struct Unpublish: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Stop publishing an App: harmonyd drops it from the catalog and from every account given it built in.")

    @Argument(help: "The App's id, such as alight.")
    var app: String

    func run() async throws {
      let output = try await BoxConnection.production().run(try .unpublishApp(app), timeout: .seconds(60))
      print(output.text)
    }
  }
}
