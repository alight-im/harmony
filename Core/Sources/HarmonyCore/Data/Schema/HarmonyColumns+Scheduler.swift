import KwiftDB

/// Columns of the scheduler's tables and of plugin hooks (docs/SCHEDULER.md,
/// docs/PLUGIN_ARCHITECTURE.md, Hooks).
extension HarmonyColumns {
  static func bytes(_ name: String, optional: Bool = true) -> Column { Column(name: name, type: .bytes, optional: optional) }

  static var pluginHooks: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.pluginHooks.name,
        columns: [
          text("owner"), text("app"), text("hook"), text("event"), text("operation"), text("page", optional: true),
          number("created"), number("updated"),
        ],
        primaryKey: ["owner", "app", "hook"]
      )
    }
  }

  static var timers: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.timers.name,
        columns: [
          text("owner"), text("timer"), text("target"), text("app", optional: true), text("operation", optional: true),
          bytes("payload"), document("schedule", optional: false), text("state"), number("nextRun"),
          text("createdBy"), number("created"), number("updated"),
        ],
        primaryKey: ["owner", "timer"],
        indexes: [IndexSchema(name: "by-next", columns: ["state", "nextRun"])]
      )
    }
  }

  static var scheduledRuns: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.scheduledRuns.name,
        columns: [
          text("owner"), text("run"), text("timer", optional: true), text("kind"), text("app"), text("operation"),
          bytes("payload"), text("hook", optional: true), text("event", optional: true), text("page", optional: true),
          number("version", optional: true), text("change", optional: true), number("due"), text("state"),
          number("attempts"), text("device", optional: true), text("call", optional: true),
          text("error", optional: true), number("ended", optional: true), number("created"), number("updated"),
        ],
        primaryKey: ["owner", "run"],
        indexes: [IndexSchema(name: "by-state-due", columns: ["state", "due"])]
      )
    }
  }
}
