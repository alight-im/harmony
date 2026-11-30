import KwiftDB

/// Columns of the model usage table (docs/USAGE.md, What is recorded).
extension HarmonyColumns {
  static var modelUsage: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.modelUsage.name,
        columns: [
          text("owner"), text("call"), number("at"), text("purpose"), text("job", optional: true),
          text("conversation", optional: true), text("reply", optional: true), number("round"), number("attempt"),
          text("provider"), text("model"), text("login", optional: true), text("status"),
          number("httpStatus", optional: true), text("error", optional: true), number("inputTokens"),
          number("cacheReadTokens"), number("cacheWriteTokens"), number("outputTokens"), number("reasoningTokens"),
          number("costMicros"), number("durationMs"), number("firstOutputMs", optional: true), number("messages"),
          number("tools"), number("systemCharacters"), number("blocks"), text("toolsHash"), text("systemHash"),
          text("cacheLifetime"), text("cacheOutcome"), text("cacheCause", optional: true),
          text("cacheDetail", optional: true), number("missedTokens"), list("windows", optional: true),
        ],
        primaryKey: ["owner", "call"]
      )
    }
  }
}
