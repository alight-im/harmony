import KwiftDB

/// Columns of the feedback reports table (docs/DATA.md, Feedback reports).
extension HarmonyColumns {
  static var feedbackReports: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.feedbackReports.name,
        columns: [
          text("owner"), text("report"), text("kind"), text("text"), text("screenshot", optional: true),
          text("device"), text("system"), text("app"), text("screen"), text("conversation", optional: true),
          text("diagnostics", optional: true), number("created"),
        ],
        primaryKey: ["owner", "report"]
      )
    }
  }
}
