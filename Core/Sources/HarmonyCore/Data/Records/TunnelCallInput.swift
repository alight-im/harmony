import Foundation

/// What a tunnel call asks the computer to do: the tool and its arguments
/// (docs/DATA.md, Tunnel).
public struct TunnelCallInput: Codable, Sendable, Equatable {
  /// How long a script may run by default, in seconds.
  public static let defaultTimeout: Int64 = 600
  /// The longest a script may run, in seconds.
  public static let longestTimeout: Int64 = 1_800

  /// The tool name is kept as text so a future or unsupported tool cannot
  /// make an entire tunnel-call query fail to decode.
  public var tool: String
  /// Swift source passed to either script tool.
  public var script: String?
  /// Replacements to validate and apply before the script runs.
  public var patches: [TunnelTextReplacement]?
  /// A V4A patch applied directly to the selected Work folder.
  public var patch: String?
  /// Seconds the script may run.
  public var timeout: Int64?
  /// A `host_call`'s HSR host request, as the HSR host reads it.
  public var request: Data?
  /// A `bash` call's shell command (BASH_MODE.md).
  public var command: String?

  public init(
    tool: TunnelTool, script: String? = nil, patches: [TunnelTextReplacement]? = nil, patch: String? = nil,
    timeout: Int64? = nil, request: Data? = nil, command: String? = nil
  ) {
    self.request = request
    self.command = command
    self.tool = tool.rawValue
    self.script = script
    self.patches = patches
    self.patch = patch
    self.timeout = timeout
  }

  public init(
    toolName: String, script: String? = nil, patches: [TunnelTextReplacement]? = nil, patch: String? = nil,
    timeout: Int64? = nil, request: Data? = nil, command: String? = nil
  ) {
    self.request = request
    self.command = command
    self.tool = toolName
    self.script = script
    self.patches = patches
    self.patch = patch
    self.timeout = timeout
  }

  /// The seconds the call may run on the computer.
  public var allowedSeconds: Int64 {
    min(max(timeout ?? Self.defaultTimeout, 1), Self.longestTimeout)
  }

}
