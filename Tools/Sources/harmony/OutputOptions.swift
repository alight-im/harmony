import ArgumentParser
import Foundation
import HarmonyManagement

/// `--json`, which every command takes: one JSON document on standard output
/// instead of lines for people (docs/CLI.md, Goals).
struct OutputOptions: ParsableArguments {
  @Flag(help: "Print one JSON document instead of text.")
  var json = false

  /// Prints `value` as JSON, or `text` for people.
  func print<Value: Encodable>(_ value: Value, text: () -> String) throws {
    if json {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      Console.standard(String(decoding: try encoder.encode(value), as: UTF8.self))
    } else {
      Console.standard(text())
    }
  }
}
