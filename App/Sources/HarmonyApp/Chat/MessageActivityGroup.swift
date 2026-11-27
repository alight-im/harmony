import HarmonyClient
import HarmonyCore

/// A run of the model's activity in a reply, between two things it showed
/// (text or an artifact card): the thinking and the tool calls, in order.
struct MessageActivityGroup: Identifiable, Equatable {
  /// The group's position among the reply's segments.
  var id: Int
  /// The reasoning of the group, its blocks joined with a blank line.
  var thinking: String
  /// The tool calls of the group, in order.
  var calls: [MessagePart]

  /// Whether the group has neither thinking nor calls.
  var isEmpty: Bool { thinking.isEmpty && calls.isEmpty }
}
