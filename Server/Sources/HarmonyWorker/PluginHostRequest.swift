import Foundation
import HarmonyCore

/// The HSR host request a plugin run sends to a computer, and the answer it
/// gets back: the HSR ABI's JSON (PLUGIN_ARCHITECTURE.md, HSR and Work), an
/// existing wire contract, which is why it is JSON here.
struct PluginHostRequest: Encodable, Sendable {
  var plugin: String
  var component = "plugin"
  var operation: String
  /// The notification, JSON-encoded as the HSR ABI carries payloads.
  var payload: Data
  var appID: String

  /// The request for attempt `attempt` of `run`.
  init(_ run: ScheduledRunRecord, attempt: Int64) throws {
    plugin = run.app
    operation = run.operation
    appID = run.app
    payload = try JSONEncoder().encode(PluginRunNotice(run, attempt: attempt))
  }

  /// The error a finished call's output reports, or nil when the plugin
  /// answered without one. The output is the HSR answer's JSON, base64.
  static func error(inOutput output: String?) -> String? {
    guard let output, let bytes = Data(base64Encoded: output) else {
      return "The computer answered something that is not an HSR answer: \(output?.prefix(200) ?? "nothing")"
    }
    do {
      return try JSONDecoder().decode(Answer.self, from: bytes).error
    } catch {
      return "The computer's HSR answer could not be read: \(error)"
    }
  }

  private struct Answer: Decodable {
    var error: String?
  }
}
