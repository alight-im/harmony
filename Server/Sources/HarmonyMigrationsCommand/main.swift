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

  /// Writes one line to standard output at once, so a long run shows its
  /// progress even through a pipe.
  static func report(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
  }

  static func main() async {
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
          HarmonyMigrationsCommand.report("applied \(record.id) \(record.name) at \(record.applied.formatted(.iso8601)): \(record.summary)")
        }
        for pending in status.pending { HarmonyMigrationsCommand.report("pending \(pending.id) \(pending.name)") }
        if status.pending.isEmpty { HarmonyMigrationsCommand.report("up to date") }
      case .rehearse:
        let applied = try await migrator.rehearse { HarmonyMigrationsCommand.report($0) }
        if applied.isEmpty { HarmonyMigrationsCommand.report("nothing pending") }
        for record in applied { HarmonyMigrationsCommand.report("would apply \(record.id) \(record.name): \(record.summary)") }
      case .apply:
        let database = try await migrator.open { HarmonyMigrationsCommand.report($0) }
        try await database.close()
        HarmonyMigrationsCommand.report("up to date")
      case .abandon:
        if try migrator.abandonInterruptedRun(log: { HarmonyMigrationsCommand.report($0) }) == nil { HarmonyMigrationsCommand.report("no run was interrupted") }
      case .checkpoint:
        guard let destination else { throw KwiftDBError.io("checkpoint needs a destination") }
        try migrator.checkpoint(into: destination)
        HarmonyMigrationsCommand.report("checkpoint written to \(destination.path)")
      case .survey:
        guard let survey = try await HarmonyMigrations.surveyKeyspaceEncoding(directory: directory, log: { HarmonyMigrationsCommand.report($0) }) else {
          HarmonyMigrationsCommand.report("migration 1 is already applied")
          return true
        }
        for line in survey.lines { HarmonyMigrationsCommand.report(line) }
        return !survey.wouldRefuse
      case .restore:
        guard let destination else { throw KwiftDBError.io("restore needs a checkpoint") }
        try await migrator.restore(destination, log: { HarmonyMigrationsCommand.report($0) })
      case .placement:
        for line in try await KeyspaceRowPlacement.report(directory: directory, log: { HarmonyMigrationsCommand.report($0) }) { HarmonyMigrationsCommand.report(line) }
      }
      return true
    }
  }
}
