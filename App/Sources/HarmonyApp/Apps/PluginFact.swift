import Foundation

/// One row of a plugin's information table: "Developer — OpenAI".
struct PluginFact: Identifiable, Hashable, Sendable {
  var id: String { label }
  var label: String
  var value: String
  /// Where the value leads; a linked value shows in the accent blue.
  var link: URL?
}
