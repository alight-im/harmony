import KwiftDB

/// Columns of the librarian's tables.
extension HarmonyColumns {
  /// Requests Work scripts made of the librarian, and their answers
  /// (docs/DATA.md, Asking the librarian).
  static var librarianAsks: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.librarianAsks.name,
        columns: [
          text("owner"), text("ask"), text("conversation", optional: true), text("request"), text("state"),
          document("answer"), text("failure", optional: true), text("instance", optional: true),
          number("created"), number("updated"),
        ],
        primaryKey: ["owner", "ask"]
      )
    }
  }
}
