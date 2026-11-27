import Foundation
import KwiftDB

/// The ids the catalog gives tables and their indexes, read from raw catalog
/// keys so the numbers inside need no particular key encoding.
///
/// Row keys carry a table id, `("t", tableId, …)`, and index keys an index
/// id, `("i", indexId, …)`. Both come from the catalog's one id counter, so
/// a reading of an index key's id is looked up among index ids only, and a
/// row key's among table ids only.
struct KeyspaceCatalog: Sendable, Equatable {
  /// Table names by table id.
  var tables: [Int: String] = [:]
  /// Index names, `table.index`, by index id.
  var indexes: [Int: String] = [:]

  /// Reads every `("c", "table", name)` entry.
  ///
  /// - Throws: When a catalog entry is not a table record with integer ids.
  static func read(_ database: Database) async throws -> KeyspaceCatalog {
    var catalog = KeyspaceCatalog()
    let prefix: [UInt8] = [32, 99, 0, 1, 32] + Array("table".utf8) + [0, 1]
    var end = prefix
    end[end.count - 1] = 2
    for entry in try await database.scanKeys(from: prefix, to: end) where entry.key.starts(with: prefix) {
      let components = try KeyspaceKeyBytes.components(of: entry.key)
      guard components.count == 3, case .text(let name) = components[2] else {
        throw KwiftDBError.corruptStorage("catalog key \(KeyspaceMigrationRefusal.hex(entry.key)) is not (c, table, name)")
      }
      guard case .document(let document) = try ValueCodec.decode(Data(entry.value)),
            let id = integer(document["id"] ?? nil)
      else {
        throw KwiftDBError.corruptStorage("catalog entry for table \(name) has no integer id")
      }
      catalog.tables[id] = name
      guard case .list(let indexes)? = document["indexes"] ?? nil else { continue }
      for index in indexes {
        guard case .document(let record) = index, case .text(let indexName)? = record["name"] ?? nil,
              let indexId = integer(record["id"] ?? nil)
        else {
          throw KwiftDBError.corruptStorage("catalog entry for table \(name) has an index without a name and an integer id")
        }
        catalog.indexes[indexId] = "\(name).\(indexName)"
      }
    }
    return catalog
  }

  private static func integer(_ value: Value?) -> Int? {
    guard case .number(let number)? = value else { return nil }
    return Int(number.description)
  }
}
