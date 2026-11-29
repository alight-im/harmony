import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony project pin|unpin <project>`: pins a project to the top of the
/// apps' Projects list, as their swipe and menu do (docs/CLI.md;
/// docs/DATA.md, Projects).
struct ProjectCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "project",
    abstract: "Pin or unpin a project.",
    subcommands: [Pin.self, Unpin.self]
  )

  struct Pin: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "pin", abstract: "Pin a project to the top of the list.")

    @Argument(help: "The project's id or exact title.")
    var project: String

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      let project = project
      let title = try await connection.resolve().connect { try await ProjectCommand.setPinned(true, project, on: $0) }
      print("pinned \(title)")
    }
  }

  struct Unpin: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "unpin", abstract: "Unpin a project.")

    @Argument(help: "The project's id or exact title.")
    var project: String

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      let project = project
      let title = try await connection.resolve().connect { try await ProjectCommand.setPinned(false, project, on: $0) }
      print("unpinned \(title)")
    }
  }

  /// Saves `reference`'s project as it is, pinned or not; answers its title.
  static func setPinned(_ pinned: Bool, _ reference: String, on connection: HarmonyConnection) async throws -> String {
    let projects = try await connection.projects().synced()
    guard let project = projects.first(where: { $0.project == reference }) ?? projects.first(where: { $0.title == reference })
    else { throw ValidationError("no project has the id or title \(reference)") }
    try await connection.saveProject(
      ProjectSave(
        project: project.project, title: project.title, description: project.description,
        archived: project.archived != nil, pinned: pinned, at: Int64(Date().timeIntervalSince1970 * 1000)))
    return project.title
  }
}
