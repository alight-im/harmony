import Foundation
import KwiftDB

/// `harmony-database-repair`: finds and salvages damaged sorted tables in a
/// stopped server's data directory (docs/DATA.md, Repairing damaged tables).
///
///     harmony-database-repair damage <data directory>
///     harmony-database-repair salvage <data directory> <table number>
///
/// `damage` reads every block of every table, its filter included, and lists
/// the unreadable ones; it changes nothing. `salvage` first takes a checkpoint into
/// `migration-checkpoints/<time>-before-salvage-<table>`, then replaces the
/// table with its readable entries, keeps the damaged file as
/// `<table>.table.corrupt`, and reads every block again. Anything else is a
/// usage error that touches nothing.
@main
enum HarmonyDatabaseRepairCommand {
  static let usage = """
    usage: harmony-database-repair damage <data directory>
           harmony-database-repair salvage <data directory> <table number>
    """

  /// Writes one line to standard output at once, so a long run shows its
  /// progress even through a pipe.
  static func say(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
  }

  static func main() async {
    let arguments = Array(CommandLine.arguments.dropFirst())
    let valid = (arguments.count == 2 && arguments.first == "damage")
      || (arguments.count == 3 && arguments.first == "salvage" && arguments[2].allSatisfy(\.isNumber) && !arguments[2].isEmpty)
    guard valid else {
      FileHandle.standardError.write(Data((usage + "\n").utf8))
      exit(64)
    }
    let directory = URL(filePath: arguments[1], directoryHint: .isDirectory)
    do {
      guard FileManager.default.fileExists(atPath: directory.appending(path: "MANIFEST").path) else {
        throw KwiftDBError.io("\(directory.path) holds no database (no MANIFEST)")
      }
      if arguments[0] == "damage" {
        try report(directory)
      } else {
        try await salvage(arguments[2], in: directory)
      }
    } catch {
      FileHandle.standardError.write(Data("harmony-database-repair \(arguments[0]) failed: \(error)\n".utf8))
      exit(1)
    }
  }

  static func report(_ directory: URL) throws {
    let damaged = try Store.damagedTables(in: directory)
    if damaged.isEmpty { say("every table reads cleanly") }
    for table in damaged { describe(table) }
  }

  static func salvage(_ number: String, in directory: URL) async throws {
    let checkpoints = directory.appending(path: "migration-checkpoints", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: checkpoints, withIntermediateDirectories: true)
    let milliseconds = Int64((Date().timeIntervalSince1970 * 1000).rounded())
    let checkpoint = checkpoints.appending(path: "\(milliseconds)-before-salvage-\(number)", directoryHint: .isDirectory)
    try Store.checkpoint(closedDirectory: directory, into: checkpoint)
    say("checkpoint taken: \(checkpoint.path)")
    let salvaged = try Store.salvageTable(number: number, in: directory)
    describe(salvaged)
    say("salvaged table \(number); the damaged file is \(number).table.corrupt")
    let database = try Database(directory: directory)
    do {
      try await database.verify()
    } catch {
      try await database.close()
      throw error
    }
    try await database.close()
    say("every table reads cleanly")
  }

  static func describe(_ table: DamagedTable) {
    say("table \(table.number) (level \(table.level)): \(table.lost.count) of \(table.blocks) data blocks unreadable")
    if let indexFailure = table.indexFailure { say("  index unreadable (blocks recovered by walking the file): \(indexFailure)") }
    if let filterFailure = table.filterFailure { say("  filter unreadable (rebuilt by salvage, nothing lost): \(filterFailure)") }
    for block in table.lost {
      let opening = block.firstIsInclusive ? "from" : "after"
      say("  block \(block.block): keys \(opening) \(hex(block.keysAfter)) through \(hex(block.lastKey)): \(block.reason)")
    }
  }

  static func hex(_ key: [UInt8]) -> String {
    let digits = Array("0123456789abcdef")
    return String(key.prefix(80).flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 0xf)]] })
  }
}
