import Foundation
import KwiftDB

/// Where the row keyspace's rows sit, read from a database no one has open:
/// for each table id a row key carries, how many rows, which table the
/// catalog gives that id under each encoding reading, and the field names of
/// the first row, so a row filed under the wrong table shows at once.
///
/// Read-only; meant for a checkpoint copy (``DatabaseMigrator/checkpoint(into:)``).
public enum KeyspaceRowPlacement {
  /// One line per table id found in row keys, then the catalog.
  public static func report(directory: URL, log: @Sendable (String) -> Void) async throws -> [String] {
    let database = try Database(directory: directory)
    do {
      let lines = try await report(database, log: log)
      try await database.close()
      return lines
    } catch {
      try await database.close()
      throw error
    }
  }

  private struct Placement {
    var rows = 0
    var specInteger: Int?
    var legacyInteger: Int?
    var sampleFields: [String] = []
  }

  private static func report(_ database: Database, log: @Sendable (String) -> Void) async throws -> [String] {
    let catalog = try await KeyspaceCatalog.read(database)
    var placements: [[UInt8]: Placement] = [:]
    var scanned = 0
    let clock = ContinuousClock()
    var lastLog = clock.now
    try await database.scanEach(from: [32, 116, 0, 1], to: [32, 116, 0, 2]) { entry in
      scanned += 1
      if clock.now - lastLog > .seconds(3) {
        lastLog = clock.now
        log("placement: read \(scanned) rows")
      }
      let (_, spaceEnd) = try KeyspaceKeyBytes.component(entry.key, at: 0)
      let (component, idEnd) = try KeyspaceKeyBytes.component(entry.key, at: spaceEnd)
      guard case .number(let id) = component else { return }
      let idBytes = Array(entry.key[..<idEnd])
      if var placement = placements[idBytes] {
        placement.rows += 1
        placements[idBytes] = placement
        return
      }
      var placement = Placement(rows: 1, specInteger: id.specInteger, legacyInteger: id.legacyInteger)
      if case .document(let document) = try ValueCodec.decode(Data(entry.value)) {
        placement.sampleFields = document.map(\.name).sorted()
      }
      placements[idBytes] = placement
    }
    var lines = ["rows: \(scanned)"]
    for (_, placement) in placements.sorted(by: { ($0.value.specInteger ?? -1) < ($1.value.specInteger ?? -1) }) {
      let spec = placement.specInteger.map { "\($0)=\(catalog.tables[$0] ?? "none")" } ?? "non-integer"
      let legacy = placement.legacyInteger.map { "\($0)=\(catalog.tables[$0] ?? "none")" } ?? "non-integer"
      lines.append(
        "id spec \(spec) | legacy \(legacy) | \(placement.rows) rows | first row fields: \(placement.sampleFields.joined(separator: ","))")
    }
    lines.append("catalog: " + catalog.tables.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
    return lines
  }
}
