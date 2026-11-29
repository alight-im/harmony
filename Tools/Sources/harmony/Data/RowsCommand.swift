import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore
import KwiftDB

/// `harmony rows <table> [--where column=value]`: raw rows of one of the
/// account's own tables (docs/CLI.md, Data). The server answers only the
/// caller's rows and never a login's tokens or a computer's key hash.
struct RowsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "rows",
    abstract: "Read raw rows of one of the account's tables.",
    discussion: "Tables: " + HarmonyTable.allCases.map(\.rawValue).joined(separator: ", ") + ". At most 500 rows."
  )

  @Argument(help: "The table, such as conversations, messages or tunnel_calls.")
  var table: String

  @Option(name: .customLong("where"), help: "column=value; repeat for more conditions, all of which must hold.")
  var conditions: [String] = []

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let parsed = try conditions.map { text in
      guard let equals = text.firstIndex(of: "="), equals != text.startIndex else {
        throw ValidationError("--where takes column=value, not \(text)")
      }
      return RowCondition(column: String(text[..<equals]), value: String(text[text.index(after: equals)...]))
    }
    let query = RowsQuery(table: table, conditions: parsed)
    let rows = try await connection.resolve().connect { try await $0.rows(query).synced() }
    try output.print(rows) {
      rows.map { RowText(value: $0).lines.joined(separator: "\n") }.joined(separator: "\n\n")
    }
  }
}

/// A row's value as text: a document's fields one per line, nested values
/// indented, streams named.
struct RowText {
  var value: Value

  var lines: [String] { Self.lines(of: value, indent: "") }

  private static func lines(of value: Value, indent: String) -> [String] {
    switch value {
    case .document(let document):
      return document.flatMap { field in labeled("\(indent)\(field.name)", field.value, indent: indent + "  ") }
    case .list(let items):
      return items.enumerated().flatMap { index, item in labeled("\(indent)- [\(index)]", item, indent: indent + "  ") }
    default:
      return ["\(indent)\(scalar(value))"]
    }
  }

  private static func labeled(_ label: String, _ value: Value, indent: String) -> [String] {
    switch value {
    case .document, .list:
      let inner = lines(of: value, indent: indent)
      return inner.isEmpty ? ["\(label): (empty)"] : ["\(label):"] + inner
    default:
      return ["\(label): \(scalar(value))"]
    }
  }

  private static func scalar(_ value: Value) -> String {
    switch value {
    case .null: "null"
    case .bool(let flag): "\(flag)"
    case .number(let number): "\(number)"
    case .text(let text): text
    case .bytes(let bytes): "\(bytes.count) bytes"
    case .stream(let stream): "stream \(stream)"
    case .document, .list: ""
    }
  }
}

