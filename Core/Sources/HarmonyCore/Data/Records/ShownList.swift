import Foundation
import Kten

/// What a Work script showed the person (`Show`, PLUGIN_ARCHITECTURE.md,
/// Showing results), as it is stored with the call and in the reply: a table,
/// which is a list, one value's fields, a log or text (``look``).
public struct ShownList: Codable, Sendable, Equatable {
  /// One value: typed, so the app formats it for the person's language.
  public enum Value: Codable, Sendable, Equatable {
    case none
    case text(String)
    case integer(Int64)
    case number(Double)
    case flag(Bool)
  }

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
    /// Whether it stands at the end of the row, such as a state.
    public var isBadge: Bool

    public init(name: String, isBadge: Bool) {
      self.name = name
      self.isBadge = isBadge
    }
  }

  public struct Field: Codable, Sendable, Equatable {
    public var name: String
    public var value: Value

    public init(name: String, value: Value) {
      self.name = name
      self.value = value
    }
  }

  /// A button of one row (docs/DATA.md, Buttons in lists).
  public struct Action: Codable, Sendable, Equatable {
    public var name: String
    public var isDestructive: Bool
    /// The App and operation it really calls, read from the call itself.
    public var app: String
    public var operation: String
    /// What the call is given, such as the file it writes, read from it too.
    public var inputs: String?
    /// The machine it runs on.
    public var machine: String
    /// The call, kept with the script's call only: a reply's copy has none,
    /// so a device names a button and never what it runs.
    public var request: Data?

    public init(
      name: String, isDestructive: Bool, app: String, operation: String, inputs: String? = nil, machine: String,
      request: Data?
    ) {
      self.name = name
      self.isDestructive = isDestructive
      self.app = app
      self.operation = operation
      self.inputs = inputs
      self.machine = machine
      self.request = request
    }
  }

  /// The script call a list is stored with, and its place there: where its
  /// buttons' calls are.
  public struct Source: Codable, Sendable, Equatable {
    public var call: String
    public var list: Int

    public init(call: String, list: Int) {
      self.call = call
      self.list = list
    }
  }

  public struct Row: Codable, Sendable, Equatable {
    /// One value per column.
    public var cells: [Value]
    /// The section it belongs to; nil when the list has none.
    public var group: String?
    /// What opening the row shows besides its cells.
    public var details: [Field]
    /// Its buttons, in order.
    public var actions: [Action]

    public init(cells: [Value], group: String?, details: [Field], actions: [Action] = []) {
      self.cells = cells
      self.group = group
      self.details = details
      self.actions = actions
    }
  }

  public var title: String?
  public var columns: [Column]
  public var rows: [Row]
  /// How many rows the script had, of which ``rows`` are the first, or,
  /// for a log, the last.
  public var total: Int
  /// Nil for a list.
  public var look: Look?
  /// Whether the script asked for it in the chat (``appearsInChat``). Nil in
  /// what was stored before it could ask.
  public var inChat: Bool?
  /// Set by the server when it stores the list.
  public var source: Source?

  public init(
    title: String?, columns: [Column], rows: [Row], total: Int, look: Look? = nil, inChat: Bool? = nil
  ) {
    self.look = look
    self.inChat = inChat
    self.title = title
    self.columns = columns
    self.rows = rows
    self.total = total
  }

  /// The most bytes one call's lists may take, encoded. A reply's parts are
  /// written again at each of its steps, so what one carries stays small.
  public static let mostBytes = 32 * 1024
  /// The most lists one call shows.
  public static let mostLists = 8

  /// Whether the chat shows it, not only the script's step. What was stored
  /// before a script could say so stays in the chat.
  public var appearsInChat: Bool { inChat ?? true }

  /// The first ``mostLists`` of `lists`, in order; past that, what only the
  /// step shows goes before what the script asked to have in the chat.
  public static func kept(_ lists: [ShownList]) -> [ShownList] {
    var kept = lists
    for index in lists.indices.reversed() where kept.count > mostLists && lists[index].inChat != true {
      kept.remove(at: index)
    }
    return Array(kept.prefix(mostLists))
  }

  /// The list as a reply carries it: without its buttons' calls.
  public var withoutRequests: ShownList {
    var list = self
    for row in list.rows.indices {
      for action in list.rows[row].actions.indices { list.rows[row].actions[action].request = nil }
    }
    return list
  }

  /// `lists` within ``mostLists`` (``kept(_:)``) and ``mostBytes``: the buttons
  /// of later rows are left out first, then later rows (a log's earlier
  /// lines), never a list's title or
  /// ``total``, so the app says what is missing. Nil when there is nothing to show.
  public static func fitted(_ lists: [ShownList]) throws -> [ShownList]? {
    var fitted = kept(lists)
    guard !fitted.isEmpty else { return nil }
    while try KtenEncoder().encode(fitted).count > mostBytes {
      let buttoned = fitted.map { list in list.rows.indices.filter { !list.rows[$0].actions.isEmpty } }
      if let most = buttoned.indices.max(by: { buttoned[$0].count < buttoned[$1].count }), !buttoned[most].isEmpty {
        for row in buttoned[most].suffix((buttoned[most].count + 1) / 2) { fitted[most].rows[row].actions = [] }
        continue
      }
      guard let longest = fitted.indices.max(by: { fitted[$0].rows.count < fitted[$1].rows.count }),
        !fitted[longest].rows.isEmpty
      else { return nil }
      let cut = (fitted[longest].rows.count + 1) / 2
      // A log's end says how it went.
      if case .log = fitted[longest].look {
        fitted[longest].rows.removeFirst(cut)
      } else {
        fitted[longest].rows.removeLast(cut)
      }
    }
    return fitted
  }
}
