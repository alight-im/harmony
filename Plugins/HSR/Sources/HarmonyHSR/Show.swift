// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(WASILibc)
  import WASILibc
#elseif canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// The only way anything leaves a script: shows `value` to the person with
/// native views, and gives the model a short text of the same value. A list is
/// shown as rows, one value's fields as labelled rows, a command's result as
/// its log and exit code, and text or a number as text.
///
/// ```swift
/// Show(try HSR.files.search("Sendable").in("apps").run())
/// Show(machines)
///   .title("Your machines")
///   .column("Machine", \.instanceID)
///   .badge("State", \.state?.name)
///   .grouped(by: \.region)
///   .inChat()
/// ```
///
/// What is shown is on the script's own step; add ``inChat()`` for what answers
/// the person. Modifiers go in any order, in the same statement. Without a
/// column a list picks the row type's first single values.
public final class Show<Row> {
  private let draft: HSRShowDraft<Row>

  private init(draft: HSRShowDraft<Row>) {
    self.draft = draft
    HSRPendingShow.begin(draft)
  }

  /// The statement that made it is over: its modifiers have run.
  deinit { HSRPendingShow.finish(draft) }

  /// Shows `rows`, one list row each.
  @discardableResult
  public convenience init(_ rows: [Row]) {
    self.init(draft: HSRShowDraft(.list(rows)))
  }

  /// Shows a slice's elements, such as `rows.prefix(10)`.
  @discardableResult
  public convenience init(_ rows: ArraySlice<Row>) {
    self.init(draft: HSRShowDraft(.list(Array(rows))))
  }

  /// Shows a set's elements.
  @discardableResult
  public convenience init(_ rows: Set<Row>) where Row: Hashable {
    self.init(draft: HSRShowDraft(.list(Array(rows))))
  }

  /// Shows a dictionary's keys.
  @discardableResult
  public convenience init<Value>(_ rows: Dictionary<Row, Value>.Keys) where Row: Hashable {
    self.init(draft: HSRShowDraft(.list(Array(rows))))
  }

  /// Shows a dictionary's values.
  @discardableResult
  public convenience init<Key: Hashable>(_ rows: Dictionary<Key, Row>.Values) {
    self.init(draft: HSRShowDraft(.list(Array(rows))))
  }

  /// Shows a dictionary's entries in the order of their keys.
  @discardableResult
  public convenience init<Key: Comparable & Hashable, Value>(_ entries: [Key: Value]) where Row == (key: Key, value: Value) {
    self.init(
      draft: HSRShowDraft(
        .list(
          entries.sorted { $0.key < $1.key }.map { (key: $0.key, value: $0.value) },
          columns: [("Name", { $0.key }), ("Value", { $0.value })])))
  }

  /// Shows text as text.
  @discardableResult
  public convenience init<Text: StringProtocol>(_ text: Text) where Row == String {
    let text = String(text)
    self.init(draft: HSRShowDraft(.text(text), value: text))
  }

  /// Shows matching lines as a search result does.
  @discardableResult
  public convenience init(_ matches: [HSRMatch]) where Row == HSRMatch {
    self.init(
      draft: HSRShowDraft(
        .list(
          matches, columns: [("File", { $0.path }), ("Line", { $0.line }), ("Text", { $0.text })],
          line: { $0.description })))
  }

  /// Shows a result the way its type says.
  @discardableResult
  public convenience init<Value: HSRShowable>(_ value: Value) where Value.Row == Row {
    self.init(draft: HSRShowDraft(value.look))
  }

  /// Shows any other value by its shape: its fields, or itself as text.
  /// Disfavored, so a list, text or a result with a look of its own never
  /// reads as a value of unknown shape.
  @_disfavoredOverload
  @discardableResult
  public convenience init(_ value: Row) {
    var single: Any = value
    while let optional = single as? any HSROptionalValue, let wrapped = optional.wrappedValue { single = wrapped }
    let parts = Mirror(reflecting: single)
    if HSRShownValue(single: single) == nil, !parts.children.isEmpty,
      parts.displayStyle == .struct || parts.displayStyle == .class || parts.displayStyle == .tuple
    {
      self.init(draft: HSRShowDraft(.fields(value)))
    } else {
      // Any other sequence reads as its elements, a line each.
      let text =
        HSRShownValue(single: single)?.description
        ?? (single as? any Sequence).map { Self.lines(describing: $0) } ?? "\(single)"
      self.init(draft: HSRShowDraft(.text(text), value: value))
    }
  }

  private static func lines(describing sequence: some Sequence) -> String {
    sequence.map { "\($0)" }.joined(separator: "\n")
  }

  /// Puts it in the chat too, not only on the script's step: for what
  /// answers the person.
  @discardableResult
  public func inChat() -> Show {
    draft.isInChat = true
    return self
  }

  /// The title.
  @discardableResult
  public func title(_ title: String) -> Show {
    draft.title = title
    return self
  }

  /// Adds a column; the first one is each row's name.
  @discardableResult
  public func column<Value>(_ name: String, _ value: @escaping (Row) -> Value) -> Show {
    draft.columns.append((HSRShownList.Column(name: name, style: .plain), value))
    return self
  }

  /// Adds a column shown at the end of the row, such as a state.
  @discardableResult
  public func badge<Value>(_ name: String, _ value: @escaping (Row) -> Value) -> Show {
    draft.columns.append((HSRShownList.Column(name: name, style: .badge), value))
    return self
  }

  /// Adds a value the person sees when they open a row, and the model does not read.
  @discardableResult
  public func detail<Value>(_ name: String, _ value: @escaping (Row) -> Value) -> Show {
    draft.details.append((name, value))
    return self
  }

  /// Puts the rows in sections by `value`.
  @discardableResult
  public func grouped<Value>(by value: @escaping (Row) -> Value) -> Show {
    draft.group = value
    return self
  }

  /// Adds a button to every row. `call` makes one HSR call for the row; it is
  /// written down now, and made only when the person presses the button and
  /// confirms, so a call that needs the person's agreement passes it:
  ///
  /// ```swift
  /// .action("Clear", destructive: true) { try HSRAWS.removeObjects($0.uri, confirmed: true) }
  /// ```
  ///
  /// Only HSR calls are written down: a `Task.detached` or a direct file write
  /// inside `call` runs at once, while the list is made.
  @discardableResult
  public func action<Answer>(
    _ name: String, destructive: Bool = false, _ call: @escaping (Row) throws -> Answer
  ) -> Show {
    draft.actions.append((name, destructive, call))
    return self
  }

  /// What the modifiers describe.
  var list: HSRShownList { draft.list }
  /// Why buttons were left out, for the model; one line each.
  var problems: [String] { draft.problems }
}

/// A value a script shows, held until the statement that shows it is over.
private protocol HSRPendingDraft: AnyObject {
  func send()
}

/// What one ``Show`` says, gathered from its modifiers.
final class HSRShowDraft<Row>: HSRPendingDraft {
  private let look: HSRLook<Row>
  /// The value a text stands for, which columns a script adds are read from.
  private let value: Row?
  var title: String?
  var columns: [(column: HSRShownList.Column, value: (Row) -> Any)] = []
  var details: [(name: String, value: (Row) -> Any)] = []
  var group: ((Row) -> Any)?
  var actions: [(name: String, isDestructive: Bool, call: (Row) throws -> Any)] = []
  var isInChat = false
  private(set) var problems: [String] = []

  init(_ look: HSRLook<Row>, value: Row? = nil) {
    self.look = look
    self.value = value
  }

  var list: HSRShownList { described.list }

  /// Sends it to the person, then writes the model's text of it to the
  /// script's output, which is how the model reads it.
  fileprivate func send() {
    let described = described
    var shown = false
    var failure: String?
    do {
      shown = try HSRRemoteCall.call(plugin: "HSR", operation: "show", request: described.list, as: Bool.self)
    } catch {
      failure = "This could not be shown to the person: \(describe(error))"
    }
    print(described.text(shown))
    if let failure { print(failure) }
    for problem in problems { print(problem) }
    #if os(WASI)
      // A monitor's lines reach the model as they are shown.
      fflush(nil)
    #endif
  }

  /// What travels to the person, and what the model reads of it.
  private var described: (list: HSRShownList, text: (Bool) -> String) {
    switch look {
    case .list(let rows, let title, let own, let total, let note, let line):
      let chosen = chosenColumns(else: own, of: rows)
      var list = table(rows, columns: chosen, total: total ?? rows.count)
      list.title = self.title ?? title
      // Columns the script named replace the type's own line.
      let lines = columns.isEmpty ? line.map { line in rows.prefix(HSRShownList.mostRows).map(line) } : nil
      return (list, { list.text(shown: $0, note: note, lines: lines) })
    case .fields(let value):
      let chosen = chosenColumns(else: Self.fields(of: value), of: [value])
      var list = table([value], columns: chosen, total: 1)
      list.look = .fields
      return (list, { list.text(shown: $0) })
    case .log(let output, let exitCode):
      ignoreRowModifiers()
      let lines = Self.lines(of: output)
      let list = written(lines.suffix(HSRShownList.mostRows), name: "Output", total: lines.count, look: .log(exitCode: exitCode))
      return (list, { _ in (output.isEmpty || output.hasSuffix("\n") ? output : output + "\n") + "exit code \(exitCode)" })
    case .text(let text):
      if let value, !columns.isEmpty || !actions.isEmpty {
        let own: [(name: String, value: (Row) -> Any)] = [("Value", { $0 })]
        let list = table([value], columns: chosenColumns(else: own, of: [value]), total: 1)
        return (list, { list.text(shown: $0) })
      }
      let lines = Self.lines(of: text)
      let list = written(lines.prefix(HSRShownList.mostRows), name: "Text", total: lines.count, look: .text)
      let title = title
      return (list, { _ in (title.map { $0 + "\n" } ?? "") + text })
    }
  }

  private func chosenColumns(
    else own: [(name: String, value: (Row) -> Any)], of rows: [Row]
  ) -> [(column: HSRShownList.Column, value: (Row) -> Any)] {
    if !columns.isEmpty { return columns }
    if !own.isEmpty { return own.map { (HSRShownList.Column(name: $0.name, style: .plain), $0.value) } }
    return Self.ownColumns(of: rows)
  }

  private func table(
    _ rows: [Row], columns: [(column: HSRShownList.Column, value: (Row) -> Any)], total: Int
  ) -> HSRShownList {
    HSRShownList(
      title: title, columns: columns.map(\.column),
      rows: rows.prefix(HSRShownList.mostRows).map { row in
        HSRShownList.Row(
          cells: columns.map { Self.shown($0.value(row)) },
          group: group.map { Self.shown($0(row)).description },
          details: details.prefix(HSRShownList.mostDetails).map {
            HSRShownList.Field(name: $0.name, value: Self.shown($0.value(row)))
          },
          actions: buttons(of: row))
      },
      total: total, inChat: isInChat)
  }

  /// Text as a table of one column, one row a line, so it keeps the same
  /// limits as any list.
  private func written(
    _ lines: ArraySlice<String>, name: String, total: Int, look: HSRShownList.Look
  ) -> HSRShownList {
    HSRShownList(
      title: title, columns: [HSRShownList.Column(name: name, style: .plain)],
      rows: lines.map { HSRShownList.Row(cells: [Self.shown($0)], group: nil, details: []) },
      total: total, look: look, inChat: isInChat)
  }

  private func ignoreRowModifiers() {
    guard !columns.isEmpty || !details.isEmpty || group != nil || !actions.isEmpty else { return }
    let problem = "Columns, details, sections and buttons are for lists and fields: they were left out."
    if !problems.contains(problem) { problems.append(problem) }
  }

  /// `row`'s buttons. One whose call cannot be written down is left out.
  private func buttons(of row: Row) -> [HSRShownList.Action] {
    actions.prefix(HSRShownList.mostActions).compactMap { action in
      do {
        return HSRShownList.Action(
          name: action.name, isDestructive: action.isDestructive, call: try HSRCallRecorder.call { try action.call(row) })
      } catch {
        let problem = "Button \"\(action.name)\" was left out: \(describe(error))"
        if !problems.contains(problem) { problems.append(problem) }
        return nil
      }
    }
  }

  /// `text`'s lines, without the empty one after a last newline.
  private static func lines(of text: String) -> [String] {
    var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    if lines.last == "" { lines.removeLast() }
    return lines
  }

  private static func shown(_ value: Any) -> HSRShownValue {
    HSRShownValue(single: value) ?? HSRShownValue(clipping: "\(value)")
  }

  /// Every named part of `value`.
  private static func fields(of value: Row) -> [(name: String, value: (Row) -> Any)] {
    names(of: value).prefix(HSRShownList.mostDetails).map { name in (name, { part(name, of: $0) }) }
  }

  private static func names(of value: Any) -> [String] {
    Mirror(reflecting: unwrapped(value)).children.compactMap(\.label)
  }

  private static func part(_ name: String, of value: Any) -> Any {
    Mirror(reflecting: unwrapped(value)).children.first { $0.label == name }?.value ?? HSRShownValue.none
  }

  private static func unwrapped(_ value: Any) -> Any {
    var value = value
    while let optional = value as? any HSROptionalValue, let wrapped = optional.wrappedValue { value = wrapped }
    return value
  }

  /// The first few of the row type's fields that hold a single value in at
  /// least one row; the row itself when it is one.
  private static func ownColumns(of rows: [Row]) -> [(column: HSRShownList.Column, value: (Row) -> Any)] {
    var names: [String] = []
    for row in rows.prefix(HSRShownList.mostRows) where names.count < 4 && HSRShownValue(single: row) == nil {
      for child in Mirror(reflecting: unwrapped(row)).children where names.count < 4 {
        guard let name = child.label, !names.contains(name), let value = HSRShownValue(single: child.value),
          value != .none
        else { continue }
        names.append(name)
      }
    }
    guard !names.isEmpty else { return [(HSRShownList.Column(name: "Value", style: .plain), { $0 })] }
    return names.map { name in
      (HSRShownList.Column(name: name, style: .plain), { part(name, of: $0) })
    }
  }
}

/// The values a script has described and not sent yet. A `Show`'s modifiers
/// run after it is made, so it is sent when its statement is over, or, when the
/// script keeps it, at the next one or the end. A script runs on one thread.
enum HSRPendingShow {
  nonisolated(unsafe) private static var pending: [any HSRPendingDraft] = []
  nonisolated(unsafe) private static var isSending = false
  nonisolated(unsafe) private static var sendsAtExit = false

  fileprivate static func begin(_ draft: any HSRPendingDraft) {
    #if os(WASI)
      // A button's closure only writes its call down: it shows nothing.
      guard !HSRCallRecorder.isRecording else { return }
      send()
      pending.append(draft)
      if !sendsAtExit {
        sendsAtExit = true
        atexit { HSRPendingShow.send() }
      }
    #endif
  }

  fileprivate static func finish(_ draft: any HSRPendingDraft) {
    if pending.contains(where: { $0 === draft }) { send() }
  }

  private static func send() {
    // A closure of a list being sent may make a `Show` of its own: it goes after.
    guard !isSending else { return }
    isSending = true
    defer { isSending = false }
    while !pending.isEmpty { pending.removeFirst().send() }
  }
}
