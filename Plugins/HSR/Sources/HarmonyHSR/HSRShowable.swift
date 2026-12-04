// HSR script SDK: part of the HarmonyHSR module every Work script imports.

/// A result type that says how ``Show`` presents it, to the person and to the
/// model. Built-in results and an App's own types adopt it; a type that does
/// not is shown by its shape: a list of its elements, one set of fields, or text.
///
/// ```swift
/// extension Build: HSRShowable {
///   var look: HSRLook<Step> { .list(steps, title: name) }
/// }
/// ```
public protocol HSRShowable {
  /// What one list row, or the one set of fields, is of.
  associatedtype Row
  var look: HSRLook<Row> { get }
}

/// How a shown value looks (PLUGIN_ARCHITECTURE.md, Showing results).
public enum HSRLook<Row> {
  /// One list row for each element.
  ///
  /// - `columns`: what a row shows when the script names no column of its own.
  /// - `total`: how many there were, when `rows` are only the first.
  /// - `note`: what the model reads above the rows, such as what is missing.
  /// - `line`: what the model reads for a row instead of its columns.
  case list(
    [Row], title: String? = nil, columns: [(name: String, value: (Row) -> Any)] = [], total: Int? = nil,
    note: String? = nil, line: ((Row) -> String)? = nil)
  /// One value's fields, each with its name.
  case fields(Row)
  /// What a command wrote and how it ended.
  case log(String, exitCode: Int32)
  case text(String)
}

extension HSRCommandResult: HSRShowable {
  public var look: HSRLook<Never> { .log(output, exitCode: exitCode) }
}

extension HSRSearchResult: HSRShowable {
  public var look: HSRLook<HSRMatch> {
    let summary = "\(matches.count) of \(total) matches" + (truncated ? " (truncated)" : "")
    return .list(
      matches, title: unsearched.isEmpty ? "Search results" : "Search results, not everything searched",
      columns: [("File", { $0.path }), ("Line", { $0.line }), ("Text", { $0.text })], total: total,
      note: unsearched.isEmpty ? summary : summary + "\n" + unsearched.description,
      line: { $0.description })
  }
}
