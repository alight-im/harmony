import KwiftDB

/// The fields one Harmony table's rows may and must carry, the test
/// ``KeyspaceClassifier`` applies to a row whose table id two tables claim.
struct HarmonyTableShape: Sendable {
  /// The table's name.
  var name: String
  /// Every column.
  var columns: Set<String>
  /// The columns a row cannot omit.
  var required: Set<String>

  /// Whether a row with exactly `fields` fits the table: every required
  /// column present and no field outside the schema.
  func fits(_ fields: Set<String>) -> Bool {
    !required.isEmpty && required.isSubset(of: fields) && fields.isSubset(of: columns)
  }

  /// Every Harmony table's shape, built once per classifier rather than once
  /// per row.
  ///
  /// - Throws: When a Harmony table's schema cannot be built.
  static func all() throws -> [HarmonyTableShape] {
    try HarmonyTable.allCases.map { table in
      let schema = try table.schema
      return HarmonyTableShape(
        name: table.name,
        columns: Set(schema.columns.map(\.name)),
        required: Set(schema.columns.filter { !$0.optional }.map(\.name)))
    }
  }
}
