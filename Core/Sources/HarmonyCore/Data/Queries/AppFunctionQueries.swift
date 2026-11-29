import KwiftDB

/// An App's functions a page at a time (docs/DATA.md, App functions), so an
/// App with thousands of them never sends them all.
enum AppFunctionQueries {
  static var all: [QueryFunction] { [functions] }

  /// `harmony-app-functions`: one page of the functions of the App's
  /// published version (or `version`), of one group or the ungrouped ones
  /// when `group` is given, holding every word of `search` when given, in
  /// the App's order, ``AppFunctionsQuery/pageSize`` at a time.
  static let functions = QueryFunction(name: HarmonyQueryName.appFunctions.rawValue) { run, caller, arguments in
    _ = try caller.owner
    let query = try Check.arguments(AppFunctionsQuery.self, from: arguments)
    let rows = HarmonyRows(run)
    let version: String
    if let given = query.version {
      version = given
    } else if let published = try await rows.find(AppCatalogRecord.Key(app: query.app)) {
      version = published.version
    } else {
      return try Check.answer(AppFunctionsPage(functions: [], next: nil, total: 0))
    }
    var named: [Condition] = [.equals("app", query.app), .equals("version", version)]
    if let group = query.group { named.append(.equals("group", group)) }
    var found = try await rows.all(AppFunctionRecord.self, where: named).sorted { $0.order < $1.order }
    let words = (query.search ?? "").lowercased().split(separator: " ").map(String.init)
    if !words.isEmpty {
      found = found.filter { row in
        let text = (row.function + " " + row.description).lowercased()
        return words.allSatisfy(text.contains)
      }
    }
    let total = found.count
    if let after = query.after.flatMap(Int64.init) { found = found.filter { $0.order > after } }
    let page = found.prefix(AppFunctionsQuery.pageSize)
    let next = found.count > page.count ? page.last.map { String($0.order) } : nil
    return try Check.answer(AppFunctionsPage(functions: page.map(\.details), next: next, total: total))
  }
}
