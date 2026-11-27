import Foundation
import HarmonyCore
import Kten

/// The experimental per-conversation bash tool (docs/BASH_MODE.md).
///
/// The server never runs a command itself: each use is a tunnel call that the
/// conversation's computer runs through its `harmony-tunnel` agent.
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

  /// The answer when the conversation has no computer to run commands on. It
  /// is a normal tool result, not a reply failure.
  static let noComputerResult =
    "Bash mode runs commands on this Work conversation's computer, and it has none: "
    + "choose a Work folder on one of your computers."

  /// The tool for a reply whose conversation has bash mode on: commands go to
  /// `tunnel`'s computer, and with no computer (`tunnel` nil) every use
  /// answers ``noComputerResult`` and runs nothing.
  static func bash(on tunnel: TunnelTools?) -> AgentTool<Input, String> {
    AgentTool(
      name: TunnelTool.bash.rawValue,
      performWithProgress: { input, progress in
        guard let tunnel else { return noComputerResult }
        let timeout = min(TunnelCallInput.longestTimeout, max(1, Int64(input.timeout ?? 600)))
        return try await tunnel.runCommand(input.command, timeout: timeout, progress: progress)
      }
    )
  }
}
