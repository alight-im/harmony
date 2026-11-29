/// The arguments of `harmony-rows`: one of the caller's tables and the
/// columns its rows must equal (docs/CLI.md, Data).
public struct RowsQuery: Codable, Sendable, Equatable {
  /// The table's name, as `HarmonyTable` spells it (`model_logins`).
  public var table: String
  /// Each row's column must equal its value; every condition must hold.
  public var conditions: [RowCondition]

  public init(table: String, conditions: [RowCondition] = []) {
    self.table = table
    self.conditions = conditions
  }
}

/// `column = value`, the value as text; the server reads it as the column's
/// type (a number column's value as a number, a bool column's as `true` or
/// `false`).
public struct RowCondition: Codable, Sendable, Equatable {
  public var column: String
  public var value: String

  public init(column: String, value: String) {
    self.column = column
    self.value = value
  }
}
