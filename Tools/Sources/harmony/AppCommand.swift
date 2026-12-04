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
      Publish.self, Unpublish.self, BuiltIn.self, Add.self, Enable.self, Disable.self, Current.self, Remove.self, Functions.self,
      Tools.self,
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

    @Argument(help: "The kept version, such as 2026.12.24.")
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

  /// `harmony app functions <app> [--group <group>] [--search <words>]
  /// [--after <cursor>]`: one page of an App's functions (docs/DATA.md, App
  /// functions), as `harmony-app-functions` answers the apps.
  struct Tools: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "List the executables the account's enabled Apps need on its computers, and which computers lack them.")

    @Argument(help: "One App's id, such as meshscale; all enabled Apps when left out.")
    var app: String?

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    /// One tool on one computer, as its last heartbeat reported it:
    /// `installed`, `missing`, or `unreported` (no report, or the App is
    /// not on that computer).
    struct Row: Encodable {
      var app: String
      var tool: String
      var machine: String
      var computer: String
      var state: String
    }

    func run() async throws {
      let (listings, devices) = try await connection.resolve().connect { connection in
        (try await connection.apps().synced(), try await connection.tunnelDevices().synced())
      }
      let apps = listings.filter { $0.enabled && (app == nil || $0.app == app) }
      if let app, apps.isEmpty { throw ValidationError("\(app) is not one of the account's enabled Apps.") }
      var rows: [Row] = []
      for listing in apps.sorted(by: { $0.app < $1.app }) {
        for tool in listing.details.hostTools ?? [] {
          for device in devices.sorted(by: { $0.name < $1.name }) {
            let state =
              device.missingTools?.contains(tool) == true ? "missing"
              : device.hostTools?.contains(tool) == true ? "installed" : "unreported"
            rows.append(Row(app: listing.app, tool: tool, machine: device.machine, computer: device.name, state: state))
          }
        }
      }
      try output.print(rows) {
        rows.isEmpty ? "No enabled App needs a host tool."
          : rows.map { "\($0.app)  \($0.tool)  \($0.machine) \($0.computer)  \($0.state)" }.joined(separator: "\n")
      }
    }
  }

  struct Functions: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "List an App's functions a page at a time: one group's, the ungrouped ones (--group \"\") or all, searched.")

    @Argument(help: "The App's id, such as aws.")
    var app: String

    @Option(help: "The group, such as HSRAWS.EC2; an empty one for the ungrouped functions.")
    var group: String?

    @Option(help: "Words every function listed holds in its name or description.")
    var search: String?

    @Option(help: "The page after this cursor, from the last page's next.")
    var after: String?

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let query = AppFunctionsQuery(app: app, group: group, search: search, after: after)
      let page = try await connection.resolve().connect { try await $0.appFunctions(query).synced() }
      try output.print(page) {
        var lines = page.functions.map { "\($0.name)  \($0.header)" }
        lines.append("\(page.functions.count) of \(page.total)" + (page.next.map { "; next page: --after \($0)" } ?? ""))
        return lines.joined(separator: "\n")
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

  struct BuiltIn: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "built-in",
      abstract: "Make a published App built in (every account gets it) or not (people install it themselves).")

    @Argument(help: "The App's id, such as aws.")
    var app: String

    @Argument(help: "on or off.")
    var state: String

    func run() async throws {
      guard state == "on" || state == "off" else { throw ValidationError("Say on or off, not \(state).") }
      try await AppPublisher(console: .standard).setBuiltIn(state == "on", app: app)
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
