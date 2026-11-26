import Foundation
import HarmonyCore
import Kten

/// The experimental per-conversation bash tool (docs/BASH_MODE.md).
enum BashTools {
  /// The exact input schema offered to the model.
  struct Input: KtenSchemaProviding {
    /// The complete shell command.
    var command: String
    /// Seconds before the command is stopped; 600 unless the model asks otherwise.
    var timeout: Int?

    static var ktenSchema: KtenSchema {
      .object(fields: [
        KtenField("command", schema: .string),
        KtenField("timeout", schema: .optional(.integer), required: false),
      ])
    }
  }

  /// The server-platform refusal. It is a normal tool result, not a reply failure.
  static let unavailableResult = "bash is not available on this server platform."

  /// The agent tool definition. There is one instance because it carries no state.
  static let bash: AgentTool<Input, String> = AgentTool(
    name: "bash",
    performWithProgress: { input, progress in
      guard BashCommand.available else { return unavailableResult }
      let timeout = min(1800, max(1, input.timeout ?? 600))
      let result = try await BashCommand.run(command: input.command, timeout: timeout, progress: progress)
      return result.firstLine + "\n" + TunnelCallRecord.clipped(result.output)
    }
  )
}
