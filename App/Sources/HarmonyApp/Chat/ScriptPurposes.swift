import Foundation
import HarmonyClient
import HarmonyCore

/// Each script's description, as the model gave it with the tool call that
/// ran it, found by the script's text.
struct ScriptPurposes {
  private let byScript: [String: String]

  init(messages: [ChatMessage]) {
    var byScript: [String: String] = [:]
    for part in messages.flatMap(\.parts) where part.tool == TunnelTool.runScript.rawValue
      || part.tool == TunnelTool.patchAndRunScript.rawValue
    {
      guard let purpose = part.purpose,
        let script = part.fields?.first(where: { $0.name == "script" })?.value
      else { continue }
      byScript[script] = purpose
    }
    self.byScript = byScript
  }

  /// The description of `job`'s script, or its first line when the model gave none.
  func title(of job: TunnelCallRecord) -> String {
    let script = job.input.script ?? ""
    if let purpose = byScript[script] { return purpose }
    let firstLine = script.split(separator: "\n").first.map(String.init) ?? "Script"
    return firstLine.trimmingCharacters(in: .whitespaces)
  }

  /// The description the model gave `job`'s script, if any.
  func purpose(of job: TunnelCallRecord) -> String? { byScript[job.input.script ?? ""] }
}
