import Foundation
import HarmonyCore
import KwiftDB

/// `harmony-migrations`: inspects and runs Harmony's database migrations on a
/// stopped server's data directory (docs/DATA.md, Database migrations).
///
///     harmony-migrations status <data directory>
///     harmony-migrations rehearse <data directory>
///     harmony-migrations apply <data directory>
///     harmony-migrations abandon <data directory>
///     harmony-migrations checkpoint <data directory> <destination>
///     harmony-migrations survey <directory>
///
/// `status` and `rehearse` never change the database: `rehearse` runs every
/// pending migration on a checkpoint copy and throws the copy away. `apply`
/// is what `harmonyd` does at start. `abandon` ends a run that was
/// interrupted without restoring its checkpoint, for a run known to have
/// changed nothing while the server went on writing.
///
/// `checkpoint` writes a copy of a stopped server's database into
/// `destination` (a new directory on the same file system, outside the data
/// directory): tables are hard-linked, so it takes seconds and the server
/// can start again at once. It refuses while a migration run or a restore is
/// unfinished. `survey` then reads that copy while the server serves: it
/// runs migration 1's rewrite without writing anything and reports, per
/// keyspace, what it would move, and every key it would refuse (unresolved
/// keys with their id readings and field names, and conflicts), exiting 3
/// when the real run would refuse. `rehearse` on the copy gives the real
/// run's timing.
///
/// Anything else is a usage error that touches nothing. The database's
/// directory lock refuses every command while `harmonyd` has it open.
@main
enum HarmonyMigrationsCommand {
  static let usage = """
    usage: harmony-migrations status <data directory>
           harmony-migrations rehearse <data directory>
           harmony-migrations apply <data directory>
           harmony-migrations abandon <data directory>
           harmony-migrations checkpoint <data directory> <destination>
           harmony-migrations survey <directory>
           harmony-migrations placement <directory>
           harmony-migrations restore <data directory> <checkpoint>
    """

  /// The exit status of a survey that finds the real run would refuse.
  static let wouldRefuseStatus: Int32 = 3

  static func main() async {
    setbuf(stdout, nil)
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard let name = arguments.first, let command = Command(rawValue: name),
          arguments.count == command.argumentCount + 1
    else {
      FileHandle.standardError.write(Data((usage + "\n").utf8))
      exit(64)
    }
    let directories = arguments.dropFirst().map { URL(filePath: $0, directoryHint: .isDirectory) }
    do {
      if try await !command.run(on: directories[0], destination: directories.dropFirst().first) {
        exit(wouldRefuseStatus)
      }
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
    case abandon
    case checkpoint
    case survey
    case placement
    case restore

    /// How many paths the command takes.
    var argumentCount: Int { self == .checkpoint || self == .restore ? 2 : 1 }

    /// Runs the command; false when a survey finds the real run would refuse.
    func run(on directory: URL, destination: URL?) async throws -> Bool {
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
      case .abandon:
        if try migrator.abandonInterruptedRun(log: { print($0) }) == nil { print("no run was interrupted") }
      case .checkpoint:
        guard let destination else { throw KwiftDBError.io("checkpoint needs a destination") }
        try migrator.checkpoint(into: destination)
        print("checkpoint written to \(destination.path)")
      case .survey:
        guard let survey = try await HarmonyMigrations.surveyKeyspaceEncoding(directory: directory, log: { print($0) }) else {
          print("migration 1 is already applied")
          return true
        }
        for line in survey.lines { print(line) }
        return !survey.wouldRefuse
      case .restore:
        guard let destination else { throw KwiftDBError.io("restore needs a checkpoint") }
        try await migrator.restore(destination, log: { print($0) })
      case .placement:
        for line in try await KeyspaceRowPlacement.report(directory: directory, log: { print($0) }) { print(line) }
      }
      return true
    }
  }
}
