import AI
import Foundation
import HarmonyCore
import KwiftDB
import ModelBoard

/// A reply's side of accounting (docs/DATA.md, Accounts): whether Harmony
/// serves it, refusing it when the plan's windows are spent, and what it
/// costs once it is done.
struct ReplyAccounting: Sendable {
  /// The model the reply runs on; nil when it uses the server's default.
  let route: ModelRoute?
  /// Whether Harmony serves the reply with its own key.
  let harmonyServed: Bool

  /// The accounting for a reply by `owner` on `route`.
  ///
  /// - Throws: ``AccountLimitError`` when the reply is Harmony-served and a
  ///   window of the account's plan is spent, or the plan does not include
  ///   free models; a database error when the account cannot be read.
  static func prepare(
    owner: String, route: ModelRoute?, harmonyServes: Bool, database: Database, now: Int64
  ) async throws -> ReplyAccounting {
    let (logins, account, custom) = try await WorkerReads.read(database) { rows in
      (
        try await rows.all(ModelLoginRecord.self, where: [.equals("owner", owner)]),
        try await rows.find(AccountRecord.Key(owner: owner)),
        try await rows.all(PlanRecord.self, where: [])
      )
    }
    let served = route.map { HarmonyServedModels.serves($0, keyed: harmonyServes, ownLogins: logins) } ?? false
    if served {
      let standing = AccountStanding(account: account, custom: custom)
      if standing.limited {
        guard standing.allows(.freeModels) else { throw AccountLimitError.notIncluded(Entitlement.freeModels.title) }
        if let resets = standing.weekly.resets(at: now), standing.weekly.isSpent(at: now) {
          throw AccountLimitError.weekly(resetsIn: resets - now)
        }
        if let resets = standing.fiveHour.resets(at: now), standing.fiveHour.isSpent(at: now) {
          throw AccountLimitError.session(resetsIn: resets - now)
        }
      }
    }
    return ReplyAccounting(route: route, harmonyServed: served)
  }

  /// What the reply's `rounds` cost at list price; nil without prices or a
  /// route.
  func charge(for rounds: [Usage], prices: ModelPrices?) async -> AccountCharge? {
    guard let prices, let route, let service = Service(rawValue: route.v2.provider) else { return nil }
    let price = await prices.price(of: route)
    let cost = rounds.reduce(Int64(0)) { $0 + price.micros(of: $1, on: service) }
    return AccountCharge(cost: cost, harmonyServed: harmonyServed)
  }
}

/// Why a Harmony-served reply is refused (docs/DATA.md, Accounts).
enum AccountLimitError: Error, LocalizedError {
  case weekly(resetsIn: Int64)
  case session(resetsIn: Int64)
  case notIncluded(String)

  var errorDescription: String? {
    switch self {
    case .weekly(let wait): "Weekly usage limit reached. Resets in \(Self.text(wait))."
    case .session(let wait): "Session usage limit reached. Resets in \(Self.text(wait))."
    case .notIncluded(let feature): "Your plan doesn't include \(feature.lowercased())."
    }
  }

  /// "2 hr 5 min", "40 min", "3 days".
  private static func text(_ milliseconds: Int64) -> String {
    let minutes = max(1, milliseconds / 60_000)
    if minutes < 60 { return "\(minutes) min" }
    let hours = minutes / 60
    if hours < 24 { return minutes % 60 == 0 ? "\(hours) hr" : "\(hours) hr \(minutes % 60) min" }
    let days = hours / 24
    return days == 1 ? "1 day" : "\(days) days"
  }
}
