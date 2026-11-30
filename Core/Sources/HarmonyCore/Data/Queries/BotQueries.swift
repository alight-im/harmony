import KwiftDB

/// The bot queries (docs/DATA.md, Queries).
enum BotQueries {
  static var all: [QueryFunction] { [bots] }

  /// The caller's bots, oldest first.
  static let bots = QueryFunction(name: HarmonyQueryName.bots.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).all(BotRecord.self, where: [.equals("owner", owner)])
    return try Check.answer(rows.sorted { ($0.created, $0.bot) < ($1.created, $1.bot) })
  }
}
