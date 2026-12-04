// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One value of a shown list: typed, so the app formats a number or a
/// yes/no for the person's language instead of drawing a script's text.
public enum HSRShownValue: Codable, Sendable, Equatable {
  case none
  case text(String)
  case integer(Int64)
  case number(Double)
  case flag(Bool)

  /// What the model reads: `-` for no value.
  public var description: String {
    switch self {
    case .none: "-"
    case .text(let text): text
    case .integer(let value): String(value)
    case .number(let value): String(value)
    case .flag(let value): value ? "yes" : "no"
    }
  }

  /// `value` when it is a single value: text, a number, a yes/no, an open
  /// string type such as `EC2.InstanceID`, or an optional of one. Nil for
  /// anything with parts.
  init?(single value: Any) {
    if let optional = value as? any HSROptionalValue {
      guard let wrapped = optional.wrappedValue else {
        self = .none
        return
      }
      self.init(single: wrapped)
      return
    }
    switch value {
    case let value as HSRShownValue: self = value
    case let value as String: self.init(clipping: value)
    case let value as Substring: self.init(clipping: String(value))
    case let value as Bool: self = .flag(value)
    case let value as any BinaryInteger: self = Int64(exactly: value).map(Self.integer) ?? .text("\(value)")
    case let value as Double: self = .number(value)
    case let value as Float: self = .number(Double(value))
    case let value as any RawRepresentable: self.init(single: value.rawValue)
    default: return nil
    }
  }

  /// `text`, cut to ``longestText`` and marked when it is longer.
  init(clipping text: String) {
    let kept = text.prefix(Self.longestText)
    self = .text(kept.endIndex == text.endIndex ? text : kept + "…")
  }

  static let longestText = 15_000
}

/// Reads an optional of any type held as `Any`.
protocol HSROptionalValue { var wrappedValue: Any? { get } }
extension Optional: HSROptionalValue { var wrappedValue: Any? { map { $0 as Any } } }

/// What a script shows the person with ``Show``, as a table: a list, one
/// value's fields, a log or text. It is what travels from the
/// script to the app, in ``HSRWire``'s encoding (PLUGIN_ARCHITECTURE.md,
/// Showing results).
public struct HSRShownList: Codable, Sendable, Equatable {
  /// How a column looks in a row.
  public enum Style: String, Codable, Sendable { case plain, badge }

  /// How the table is drawn when it is not a list.
  public enum Look: Codable, Sendable, Equatable {
    /// One row, each column a named field.
    case fields
    /// One column, a row for each line a command wrote; the last lines.
    case log(exitCode: Int32)
    /// One column, a row for each line; the first lines.
    case text
  }

  public struct Column: Codable, Sendable, Equatable {
    public var name: String
    public var style: Style
  }

  /// One named value of a row's details.
  public struct Field: Codable, Sendable, Equatable {
    public var name: String
    public var value: HSRShownValue
  }

  /// A button of one row, and the call it makes when the person presses it.
  public struct Action: Codable, Sendable, Equatable {
    public var name: String
    public var isDestructive: Bool
    public var call: HSRRecordedCall
  }

  public struct Row: Codable, Sendable, Equatable {
    /// One value per column.
    public var cells: [HSRShownValue]
    /// The section it belongs to; nil when the list has none.
    public var group: String?
    /// What opening the row shows besides its cells.
    public var details: [Field]
    /// Its buttons.
    public var actions: [Action] = []
  }

  public var title: String?
  public var columns: [Column]
  public var rows: [Row]
  /// How many rows the script had, of which ``rows`` are the first, or,
  /// for a log, the last.
  public var total: Int
  /// Nil for a list.
  public var look: Look?
  /// Whether it is shown in the chat too, not only on the script's step.
  public var inChat: Bool?

  /// The most rows, and details of one row, a list carries.
  public static let mostRows = 200
  public static let mostDetails = 40
  /// The most buttons of one row.
  public static let mostActions = 4
  /// A list or one value's fields as the model reads them: one line a row, or
  /// a field. `note` goes above the rows, and `lines` stand in for their cells.
  public func text(shown: Bool, note: String? = nil, lines rowLines: [String]? = nil) -> String {
    if look == .fields, let row = rows.first {
      var lines = title.map { [$0] } ?? []
      lines += zip(columns, row.cells).map { "\($0.name): \($1.description)" }
      if shown, !row.actions.isEmpty {
        lines.append("Buttons the person can press: " + row.actions.map(\.name).joined(separator: ", "))
      }
      return lines.joined(separator: "\n")
    }
    let name = title.map { "\"\($0)\", " } ?? ""
    let place = inChat == true ? "Shown in the chat: " : "Shown to the person: "
    var lines = [(shown ? place : "") + name + (total == 1 ? "1 row" : "\(total) rows")]
    if let note { lines.append(note) }
    if let rowLines {
      lines += rowLines
    } else if !rows.isEmpty {
      if !columns.isEmpty { lines.append(columns.map(\.name).joined(separator: " | ")) }
      lines += rows.map { $0.cells.map(\.description).joined(separator: " | ") }
    }
    if total > rows.count, !rows.isEmpty { lines.append("… \(total - rows.count) more rows") }
    var buttons: [String] = []
    for action in rows.flatMap(\.actions) where !buttons.contains(action.name) { buttons.append(action.name) }
    if shown, !buttons.isEmpty { lines.append("Buttons the person can press: " + buttons.joined(separator: ", ")) }
    return lines.joined(separator: "\n")
  }
}
