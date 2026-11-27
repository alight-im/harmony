import Foundation
import HarmonyCore
import KwiftDB

/// `harmony-migrations`: inspects and runs Harmony's database migrations on a
/// stopped server's data directory (docs/DATA.md, Database migrations).
///
///     harmony-migrations status <data directory>
///     harmony-migrations rehearse <data directory>
///     harmony-migrations apply <data directory>
///
/// `status` and `rehearse` never change the database: `rehearse` runs every
/// pending migration on a checkpoint copy and throws the copy away. `apply`
/// is what `harmonyd` does at start. Anything else is a usage error that
/// touches nothing. The database's directory lock refuses every command
/// while `harmonyd` has it open.
@main
enum HarmonyMigrationsCommand {
  static let usage = """
    usage: harmony-migrations status <data directory>
           harmony-migrations rehearse <data directory>
           harmony-migrations apply <data directory>
    """

  static func main() async {
    setbuf(stdout, nil)
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.count == 2, let command = Command(rawValue: arguments[0]) else {
      FileHandle.standardError.write(Data((usage + "\n").utf8))
      exit(64)
    }
    let directory = URL(filePath: arguments[1], directoryHint: .isDirectory)
    do {
      try await command.run(on: directory)
    } catch {
      FileHandle.standardError.write(Data("harmony-migrations \(command.rawValue) failed: \(error)\n".utf8))
      exit(1)
    }
  }

  /// The tool's commands.
  enum Command: String {
    case status
    case rehearse
    case apply

    func run(on directory: URL) async throws {
      guard FileManager.default.fileExists(atPath: directory.appending(path: "MANIFEST").path) else {
        throw KwiftDBError.io("\(directory.path) holds no database (no MANIFEST)")
      }
      let migrator = try HarmonyMigrations.migrator(dataDirectory: directory)
      switch self {
      case .status:
        let status = try await migrator.status()
        for record in status.applied {
          print("applied \(record.id) \(record.name) at \(record.applied.formatted(.iso8601)): \(record.summary)")
        }
        for pending in status.pending { print("pending \(pending.id) \(pending.name)") }
        if status.pending.isEmpty { print("up to date") }
      case .rehearse:
        let applied = try await migrator.rehearse { print($0) }
        if applied.isEmpty { print("nothing pending") }
        for record in applied { print("would apply \(record.id) \(record.name): \(record.summary)") }
      case .apply:
        let database = try await migrator.open { print($0) }
        try await database.close()
        print("up to date")
      }
    }
  }
}
