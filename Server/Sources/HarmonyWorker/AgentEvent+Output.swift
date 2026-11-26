import HarmonyCore

extension AgentEvent {
  /// Whether the event shows the person something: text, thinking or a tool.
  var isOutput: Bool {
    switch self {
    case .textDelta, .reasoningDelta, .toolStarted: true
    default: false
    }
  }
}
