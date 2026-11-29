import ArgumentParser
import Foundation
import HarmonyCore
import HarmonyManagement

/// `harmony app …`: Apps the server offers (PLUGIN_ARCHITECTURE.md, The
/// Plugins page).
struct AppCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "app",
    abstract: "Publish and unpublish Apps on the box.",
    subcommands: [Publish.self, Unpublish.self]
  )

  struct Publish: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Publish an App's .hsr: the catalog lists it; --built-in gives it to every account.")

    @Argument(help: "The App's .hsr file.")
    var file: String

    @Flag(help: "Give it to every account, enabled the first time.")
    var builtIn = false

    @Option(help: "The one Apps page section to show it in: popular or new.")
    var section: String?

    func run() async throws {
      var sections: [AppCatalogRecord.Section] = []
      if let name = section {
        guard let chosen = AppCatalogRecord.Section(rawValue: name) else {
          throw ValidationError("Unknown section \(name); use popular or new.")
        }
        sections = [chosen]
      }
      try await AppPublisher(console: .standard).publish(URL(filePath: file), builtIn: builtIn, sections: sections)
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
