/// Arguments of `harmony-tunnel-script-run`: a Swift script to run on one of
/// the caller's computers in one of its Work folders, the way a Work reply's
/// `run_script` runs it (docs/CLI.md, Live debugging).
public struct TunnelScriptRun: Codable, Sendable, Equatable {
  /// The call's id, made by the caller.
  public var call: String
  /// The computer: its tunnel device id.
  public var device: String
  /// The Work folder's path, one of the caller's `work_folders` on `device`.
  public var folder: String
  public var script: String
  /// Seconds the script may run; the default and limits of `TunnelCallInput`.
  public var timeout: Int64?
  public var at: Int64

  public init(call: String, device: String, folder: String, script: String, timeout: Int64?, at: Int64) {
    self.call = call
    self.device = device
    self.folder = folder
    self.script = script
    self.timeout = timeout
    self.at = at
  }
}
