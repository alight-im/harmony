import KwiftDB

/// Columns of the tunnel tables (docs/DATA.md, Tunnel).
extension HarmonyColumns {
  static var tunnelDevices: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.tunnelDevices.name,
        columns: [
          text("owner"), text("device"), text("name"), text("platform"), text("keyHash"),
          number("seen", optional: true), number("created"),
          list("hostTools", optional: true), list("missingTools", optional: true),
          bool("cloud", optional: true), bool("mounts", optional: true), list("keptMounts", optional: true),
          bool("limitsBots", optional: true), bool("customEndpoints", optional: true),
        ],
        primaryKey: ["owner", "device"]
      )
    }
  }

  static var tunnelCalls: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.tunnelCalls.name,
        columns: [
          text("owner"), text("call"), text("device"), text("conversation"), document("input", optional: false),
          text("folder"), text("state"), text("output", optional: true), list("loaded", optional: true),
          list("shown", optional: true), number("monitorSequence", optional: true),
          number("created"), number("updated"),
        ],
        primaryKey: ["owner", "call"],
        indexes: [byConversation]
      )
    }
  }
}
