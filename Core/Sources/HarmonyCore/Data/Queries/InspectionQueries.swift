import KwiftDB

/// The queries the `harmony` CLI reads with that the apps do not need
/// (docs/CLI.md, Data). Like every query, each reads only the caller's rows.
enum InspectionQueries {
  static var all: [QueryFunction] { [feedbackReports, rows, modelUsage] }

  /// The most rows `harmony-rows` answers.
  static let rowLimit = 500

  /// Tables `harmony-rows` refuses outright. A query's rows sync to the device
  /// that runs it, so hiding columns would not keep these off it.
  static let serverOnly: Set<HarmonyTable> = [.modelSecrets]

  /// The columns `harmony-rows` never answers, per table: a login's tokens,
  /// a sign-in in progress's PKCE and OAuth secrets, and a tunnel device's
  /// key hash.
  static let secretColumns: [HarmonyTable: Set<String>] = [
    .modelLogins: ["access", "refresh", "idToken"],
    .modelLoginRequests: ["verifier", "oauthState", "nonce", "code", "returnedState"],
    .tunnelDevices: ["keyHash"],
  ]

  /// The caller's feedback reports, newest first, each with its resolution:
  /// one by id, the newest `latest`, the page `before` a report, or only the
  /// unresolved ones (``FeedbackReportsQuery``; no arguments, every one).
  static let feedbackReports = QueryFunction(name: HarmonyQueryName.feedbackReports.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    // An older client sends no fields: every report.
    let query = try Check.arguments(FeedbackReportsQuery.self, from: arguments)
    let rows = HarmonyRows(run)
    var named: [Condition] = [.equals("owner", owner)]
    if let report = query.report { named.append(.equals("report", report)) }
    let reports = try await rows.all(FeedbackReportRecord.self, where: named)
    let resolutions = try await rows.all(FeedbackResolutionRecord.self, where: named)
    let byReport = Dictionary(resolutions.map { ($0.report, $0) }, uniquingKeysWith: { first, _ in first })
    var listed = reports.sorted { ($0.created, $0.report) > ($1.created, $1.report) }
      .map { FeedbackReportListing(report: $0, resolution: byReport[$0.report]) }
    if query.unresolved == true { listed.removeAll { $0.resolution != nil } }
    if let before = query.before, let index = listed.firstIndex(where: { $0.report.report == before }) {
      listed.removeFirst(index + 1)
    }
    if let latest = query.latest { listed = Array(listed.prefix(max(latest, 1))) }
    return try Check.answer(listed)
  }

  /// The caller's model requests from `since` until `until`, oldest first,
  /// a page of at most ``ModelUsageQuery/maximumLimit`` after `after`
  /// (docs/USAGE.md, Reading usage). Calls sort by their start, so the page
  /// is one range of the table's key.
  static let modelUsage = QueryFunction(name: HarmonyQueryName.modelUsage.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(ModelUsageQuery.self, from: arguments)
    var conditions: [Condition] = [.equals("owner", owner)]
    if let after = query.after {
      conditions.append(.compare(Comparison(column: "call", relation: .greater, value: .text(after))))
    } else {
      let first = ModelUsageRecord.callID(at: query.since, suffix: "")
      conditions.append(.compare(Comparison(column: "call", relation: .greaterOrEqual, value: .text(first))))
    }
    if let until = query.until {
      conditions.append(.compare(Comparison(column: "at", relation: .less, value: .number(Number(until)))))
    }
    if let conversation = query.conversation { conditions.append(.equals("conversation", conversation)) }
    let limit = min(max(query.limit ?? ModelUsageQuery.maximumLimit, 1), ModelUsageQuery.maximumLimit)
    return try Check.answer(try await HarmonyRows(run).all(
      ModelUsageRecord.self, where: conditions, orderedBy: [Order(column: "call")], limit: limit))
  }

  /// Up to ``rowLimit`` raw rows of one of the caller's tables (one with an
  /// `owner` column), matching every condition, in primary-key order,
  /// without ``secretColumns``.
  static let rows = QueryFunction(name: HarmonyQueryName.rows.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(RowsQuery.self, from: arguments)
    guard let known = HarmonyTable(rawValue: query.table) else {
      throw FunctionFailure.refused("no table \(query.table)")
    }
    // Before anything is read: what a query reads is what syncs.
    guard !serverOnly.contains(known) else {
      throw FunctionFailure.refused("\(known.name) is kept on the server")
    }
    guard let table = try await run.tables().table(named: known.name) else {
      throw FunctionFailure.missingTable(known.name)
    }
    let columns = Dictionary(table.schema.columns.map { ($0.name, $0.type) }, uniquingKeysWith: { first, _ in first })
    guard columns["owner"] == .text else {
      throw FunctionFailure.refused("\(known.name) is not a table of the caller's own rows")
    }
    var conditions: [Condition] = [.equals("owner", owner)]
    for condition in query.conditions {
      guard let type = columns[condition.column] else {
        throw FunctionFailure.refused("\(known.name) has no column \(condition.column)")
      }
      conditions.append(.equals(condition.column, try Self.value(condition.value, as: type, column: condition.column)))
    }
    let found = try await run.tables().query(Query(table: table, conditions: conditions, limit: rowLimit))
    let hidden = secretColumns[known] ?? []
    let rows = try found.map { document in
      Value.document(try Document(document.filter { !hidden.contains($0.name) }))
    }
    return .list(rows)
  }

  /// `text` as a value of a column of `type`.
  static func value(_ text: String, as type: ColumnType, column: String) throws -> Value {
    switch type {
    case .text: return .text(text)
    case .number: return .number(try Number(text))
    case .bool:
      guard let flag = Bool(text) else { throw FunctionFailure.refused("\(column) is true or false") }
      return .bool(flag)
    case .bytes, .list, .document, .stream:
      throw FunctionFailure.refused("\(column) is a \(type.rawValue) column; only text, number and bool columns can be matched")
    }
  }
}
