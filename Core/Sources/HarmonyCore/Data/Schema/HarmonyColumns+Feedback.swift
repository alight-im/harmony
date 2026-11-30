import KwiftDB

/// Columns of the feedback reports table (docs/DATA.md, Feedback reports).
extension HarmonyColumns {
  static var feedbackReports: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.feedbackReports.name,
        columns: [
          text("owner"), text("report"), text("kind"), text("text"), text("screenshot", optional: true),
          list("additionalScreenshots", optional: true),
          text("device"), text("system"), text("app"), text("screen"), text("conversation", optional: true),
          number("severity", optional: true), number("created"),
        ],
        primaryKey: ["owner", "report"]
      )
    }
  }

  /// Columns of the feedback resolutions table: one row per resolved report.
  static var feedbackResolutions: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.feedbackResolutions.name,
        columns: [text("owner"), text("report"), text("note"), number("resolved")],
        primaryKey: ["owner", "report"]
      )
    }
  }
}
