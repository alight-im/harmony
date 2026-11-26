/// Arguments of `harmony-conversation-loaded-tools`: HSR tools a Work script
/// loaded, to keep on its conversation (PLUGIN_ARCHITECTURE.md, Tool discovery).
struct ConversationToolsLoad: Codable, Sendable {
  var owner: String
  var conversation: String
  /// The tool names, as called (`HSR.files.read`).
  var tools: [String]
}
