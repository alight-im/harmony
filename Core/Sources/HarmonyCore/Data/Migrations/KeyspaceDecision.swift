import Foundation
import KwiftDB

/// What the keyspace number-encoding migration does with one key.
///
/// Row keys decide by table id and, where both readings of the id name a real
/// table, by which table's schema the row's fields satisfy. Index keys decide
/// by table id alone. Sequence keys (`s`, `r`) decide by whether their
/// specification reading is an integer.
enum KeyspaceDecision: Sendable, Equatable {
  /// Already specification-encoded; nothing to write.
  case correct
  /// Legacy-encoded; rewrite with every exponent shifted one higher.
  case rewriteLegacy
  /// Neither reading can be proved: both name tables the row's shape fits
  /// equally, or neither names a table. Only a person can place it.
  case unresolved
  /// Carries no numeric table id or sequence, or does not parse.
  case notNumeric

  /// Decides one key, given the catalog's table names by id.
  ///
  /// - Throws: When a Harmony table's schema cannot be built.
  static func of(_ entry: KeyValue, catalogIds: [Int: String]) throws -> KeyspaceDecision {
    let components: [RawKeyComponent]
    do {
      components = try KeyspaceKeyBytes.components(of: entry.key)
    } catch {
      return .notNumeric
    }
    guard let first = components.first, case .text(let space) = first else { return .notNumeric }
    switch space {
    case "t":
      guard components.count >= 2, case .number(let idNumber) = components[1] else { return .notNumeric }
      return try row(idNumber, value: entry.value, catalogIds: catalogIds)
    case "i":
      guard components.count >= 2, case .number(let idNumber) = components[1] else { return .notNumeric }
      return tableId(idNumber, catalogIds: catalogIds)
    case "s", "r":
      return sequence(components)
    default:
      return .notNumeric
    }
  }

  private static func row(_ idNumber: RawKeyNumber, value: [UInt8], catalogIds: [Int: String]) throws -> KeyspaceDecision {
    let specTable = idNumber.specInteger.flatMap { catalogIds[$0] }
    let legacyTable = idNumber.legacyInteger.flatMap { catalogIds[$0] }
    switch (specTable, legacyTable) {
    case let (spec?, legacy?) where spec != legacy:
      let shape = try shapeMatches(of: value)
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

  private static func tableId(_ idNumber: RawKeyNumber, catalogIds: [Int: String]) -> KeyspaceDecision {
    let specTable = idNumber.specInteger.flatMap { catalogIds[$0] }
    let legacyTable = idNumber.legacyInteger.flatMap { catalogIds[$0] }
    switch (specTable, legacyTable) {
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
  private static func sequence(_ components: [RawKeyComponent]) -> KeyspaceDecision {
    for component in components.dropFirst() {
      guard case .number(let number) = component else { continue }
      if number.specInteger == nil, number.legacyInteger != nil { return .rewriteLegacy }
    }
    return .correct
  }

  /// The Harmony tables whose schema the row's fields satisfy exactly: every
  /// required column present, no field outside the schema. A value that does
  /// not decode as a document fits no table.
  ///
  /// - Throws: When a Harmony table's schema cannot be built.
  static func shapeMatches(of value: [UInt8]) throws -> [String] {
    let document: Document
    do {
      guard case .document(let decoded) = try ValueCodec.decode(Data(value)) else { return [] }
      document = decoded
    } catch {
      return []
    }
    let fields = Set(document.map(\.name))
    var matches: [String] = []
    for table in HarmonyTable.allCases {
      let schema = try table.schema
      let columns = Set(schema.columns.map(\.name))
      let required = Set(schema.columns.filter { !$0.optional }.map(\.name))
      if !required.isEmpty, required.isSubset(of: fields), fields.isSubset(of: columns) { matches.append(table.name) }
    }
    return matches
  }
}
