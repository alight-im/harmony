import Foundation
import KwiftDB
import Logging

/// Decides, key by key, what the keyspace number-encoding migration does
/// (``KeyspaceDecision``), remembering what it worked out so a pass over
/// millions of keys repeats none of it.
///
/// Keys arrive in order, so consecutive keys share their table or index id:
/// the readings of the last id are kept and compared byte for byte before
/// anything is looked up. A row whose id two tables claim decodes its value
/// to read its field names; the tables those names fit are kept by name
/// list, since a table's rows share a handful of field lists.
struct KeyspaceClassifier: Sendable {
  private static let logger = Logger(label: "harmony.keyspace-migration")

  /// The tables and indexes the database's catalog names.
  let catalog: KeyspaceCatalog
  private let shapes: [HarmonyTableShape]
  /// Readings of every id met so far, by keyspace byte then id bytes.
  private var readings: [[UInt8]: IdReadings] = [:]
  /// The last id met: its keyspace byte, its bytes, and its readings.
  private var lastId: (space: UInt8, bytes: ArraySlice<UInt8>, readings: IdReadings)?
  /// The tables a field list fits, by the fields in stored order.
  private var fits: [[String]: [String]] = [:]

  /// The names an id's two readings give, nil where a reading names nothing.
  private struct IdReadings: Sendable {
    var specification: String?
    var legacy: String?
  }

  /// A classifier for keys of a database with `catalog`.
  ///
  /// - Throws: When a Harmony table's schema cannot be built.
  init(catalog: KeyspaceCatalog) throws {
    self.catalog = catalog
    shapes = try HarmonyTableShape.all()
  }

  /// Decides one key.
  mutating func decide(_ entry: KeyValue) -> KeyspaceDecision {
    let key = entry.key
    // Every key the migration reads starts with its keyspace, a one-letter
    // text component; anything else carries nothing to migrate.
    guard key.count > 4, key[0] == 32, key[2] == 0, key[3] == 1, KeyspaceKeyBytes.isWellFormed(key) else {
      return .notNumeric
    }
    let space = key[1]
    switch space {
    case UInt8(ascii: "t"), UInt8(ascii: "i"):
      guard key[4] == 18 || key[4] == 16, let readings = readings(of: key, space: space) else { return .notNumeric }
      return space == UInt8(ascii: "t") ? row(readings, value: entry.value) : index(readings)
    case UInt8(ascii: "s"), UInt8(ascii: "r"):
      return sequence(key)
    default:
      return .notNumeric
    }
  }

  /// The readings of the id at byte 4 of a well-formed row or index key.
  private mutating func readings(of key: [UInt8], space: UInt8) -> IdReadings? {
    let end: Int
    do {
      end = try KeyspaceKeyBytes.end(ofComponentIn: key, at: 4)
    } catch {
      // The caller checked the key is well formed; a failure here means no id.
      Self.logger.warning("a checked key did not parse; it stays where it is", metadata: ["error": "\(error)"])
      return nil
    }
    let bytes = key[4..<end]
    if let lastId, lastId.space == space, lastId.bytes == bytes { return lastId.readings }
    let cacheKey = [space] + bytes
    let found: IdReadings
    if let known = readings[cacheKey] {
      found = known
    } else {
      let number: RawKeyNumber
      do {
        guard case .number(let parsed) = try KeyspaceKeyBytes.component(key, at: 4).0 else { return nil }
        number = parsed
      } catch {
        // Unreachable for a well-formed key; a key without an id moves nowhere.
        Self.logger.warning("a key's number did not parse; it stays where it is", metadata: ["error": "\(error)"])
        return nil
      }
      let names = space == UInt8(ascii: "t") ? catalog.tables : catalog.indexes
      found = IdReadings(
        specification: number.specInteger.flatMap { names[$0] },
        legacy: number.legacyInteger.flatMap { names[$0] })
      readings[cacheKey] = found
    }
    lastId = (space, bytes, found)
    return found
  }

  private mutating func row(_ readings: IdReadings, value: [UInt8]) -> KeyspaceDecision {
    switch (readings.specification, readings.legacy) {
    case let (spec?, legacy?) where spec != legacy:
      let shape = tablesFitting(value)
      if shape == [legacy] { return .rewriteLegacy }
      if shape == [spec] { return .correct }
      return .unresolved
    case (nil, _?):
      return .rewriteLegacy
    case (_?, nil):
      return .correct
    case (_?, _?):
      return .rewriteLegacy
    case (nil, nil):
      return .unresolved
    }
  }

  private func index(_ readings: IdReadings) -> KeyspaceDecision {
    switch (readings.specification, readings.legacy) {
    case (nil, _?):
      return .rewriteLegacy
    case (_?, nil):
      return .correct
    case let (spec?, legacy?) where spec == legacy:
      return .rewriteLegacy
    case (_?, _?), (nil, nil):
      return .unresolved
    }
  }

  /// A legacy integer that is not divisible by ten reads as a non-integer
  /// under the specification reading, which proves the legacy encoding. Every
  /// other sequence key is left as it is: conservative, never wrongly
  /// rewritten.
  private func sequence(_ key: [UInt8]) -> KeyspaceDecision {
    let components: [RawKeyComponent]
    do {
      components = try KeyspaceKeyBytes.components(of: key)
    } catch {
      Self.logger.warning("a sequence key did not parse; it stays where it is", metadata: ["error": "\(error)"])
      return .notNumeric
    }
    for component in components.dropFirst() {
      guard case .number(let number) = component else { continue }
      if number.specInteger == nil, number.legacyInteger != nil { return .rewriteLegacy }
    }
    return .correct
  }

  /// The Harmony tables whose schema the row's fields satisfy exactly: every
  /// required column present, no field outside the schema. A value that does
  /// not decode as a document fits no table.
  mutating func tablesFitting(_ value: [UInt8]) -> [String] {
    let document: Document
    do {
      guard case .document(let decoded) = try ValueCodec.decode(Data(value)) else { return [] }
      document = decoded
    } catch {
      // A value that is not a document is no table's row.
      Self.logger.debug("a value did not decode as a document", metadata: ["error": "\(error)"])
      return []
    }
    let names = document.map(\.name)
    if let known = fits[names] { return known }
    let fields = Set(names)
    let found = shapes.filter { $0.fits(fields) }.map(\.name)
    fits[names] = found
    return found
  }
}
