import KwiftDB

/// Columns of the account, plan, model login and default-model tables.
extension HarmonyColumns {
  static var accounts: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.accounts.name,
        columns: [
          text("owner"), text("tier"), list("grants"), list("revokes"), number("boost"), number("created"),
          bool("blocked"), bool("enforce"), document("usage"), document("spend"),
          Column(name: "serverOwner", type: .bool, optional: true),
        ],
        primaryKey: ["owner"]
      )
    }
  }

  static var accountIdentities: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.accountIdentities.name,
        columns: [
          text("issuer"), text("subject"), text("owner"), text("linked"), number("created"),
        ],
        primaryKey: ["issuer", "subject"],
        // An account's own identities, for the Cloud's delegation
        // (docs/DATA.md, Where a conversation works).
        indexes: [IndexSchema(name: "by-owner", columns: ["owner"])]
      )
    }
  }

  static var plans: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.plans.name,
        columns: [
          text("plan"), text("name"), number("fiveHour"), number("weekly"), list("entitlements"),
          number("storage", optional: true),
        ],
        primaryKey: ["plan"]
      )
    }
  }

  static var modelLogins: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.modelLogins.name,
        columns: [
          text("owner"), text("login"), text("provider"), text("email"), number("order"), text("access"),
          text("refresh"), number("expires"), text("client", optional: true), text("idToken", optional: true),
          list("windows", optional: true), number("limited", optional: true), number("quotaUpdated", optional: true),
          list("served", optional: true), number("servedUpdated", optional: true),
          number("created"), number("updated"), text("holder", optional: true),
        ],
        primaryKey: ["owner", "login"]
      )
    }
  }

  static var modelEndpoints: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.modelEndpoints.name,
        columns: [
          text("owner"), text("device"), text("endpoint"), text("name"), text("address"), list("served"),
          list("modelContexts", optional: true), number("contextSize", optional: true),
          list("setContexts", optional: true), list("lightModels", optional: true),
          text("problem", optional: true), number("created"), number("updated"),
        ],
        primaryKey: ["owner", "device", "endpoint"])
    }
  }

  static var modelEndpointRequests: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.modelEndpointRequests.name,
        columns: [
          text("owner"), text("request"), text("name"), text("address"), text("device"),
          number("contextSize", optional: true), text("state"), text("error", optional: true),
          text("endpoint", optional: true), number("created"),
        ],
        primaryKey: ["owner", "request"])
    }
  }

  static var modelSecrets: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.modelSecrets.name,
        columns: [text("owner"), text("holder"), text("name"), text("value")],
        primaryKey: ["owner", "holder", "name"])
    }
  }

  static var modelLoginRequests: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.modelLoginRequests.name,
        columns: [
          text("owner"), text("request"), text("provider"), number("port"), text("state"),
          text("url", optional: true), text("error", optional: true), text("login", optional: true), number("created"),
          text("verifier", optional: true), text("oauthState", optional: true), text("nonce", optional: true),
          text("code", optional: true), text("returnedState", optional: true), text("client", optional: true),
          text("device", optional: true),
        ],
        primaryKey: ["owner", "request"]
      )
    }
  }

  static var defaultModels: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.defaultModels.name,
        columns: [text("scope"), document("route", optional: false)],
        primaryKey: ["scope"]
      )
    }
  }
}
