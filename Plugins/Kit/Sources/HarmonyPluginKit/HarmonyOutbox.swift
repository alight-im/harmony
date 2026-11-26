import HarmonyPluginWire

/// What the app's views asked the host for while handling a message, sent after it.
@MainActor
enum HarmonyOutbox {
  private static var pending: [PluginOutbound] = []

  static func post(_ message: PluginOutbound) { pending.append(message) }

  static func drain() -> [PluginOutbound] {
    defer { pending = [] }
    return pending
  }
}
