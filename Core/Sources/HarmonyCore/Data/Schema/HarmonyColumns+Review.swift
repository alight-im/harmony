import KwiftDB

/// Columns of the code review tables (docs/REVIEW.md, Data).
extension HarmonyColumns {
  static var reviewSettings: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.reviewSettings.name,
        columns: [
          text("owner"), list("reviewers", optional: false), document("judge", optional: false),
          text("folder", optional: true), number("updated"),
        ],
        primaryKey: ["owner"]
      )
    }
  }

  static var codeReviews: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.codeReviews.name,
        columns: [
          text("owner"), text("review"), text("system"), text("repository"), text("change"),
          text("revision", optional: true), text("title"), text("url", optional: true), document("snapshot"),
          text("folder"), list("reviewers", optional: false), document("judge", optional: false), text("state"),
          list("sessions", optional: false), list("reports", optional: false), document("decision"),
          document("publication"), text("call", optional: true), number("attempts"), number("due", optional: true),
          number("judgeRetries"), text("waiting", optional: true), text("failure", optional: true),
          number("created"), number("updated"), document("origin"),
        ],
        primaryKey: ["owner", "review"],
        indexes: [
          IndexSchema(name: "by-state", columns: ["state", "updated"]),
          IndexSchema(name: "by-change", columns: ["owner", "system", "repository", "change"]),
        ]
      )
    }
  }
}
