/// A tool a tunnel computer runs (docs/DATA.md, Tunnel).
public enum TunnelTool: String, Codable, Sendable {
  /// Runs one Swift script through the local HSR WebAssembly runtime.
  case runScript = "run_script"
  /// Validates every replacement, applies them together, then runs a Swift script.
  case patchAndRunScript = "patch_and_run_script"
  /// The former V4A patch tool: no model is offered it any more (scripts
  /// call `ApplyPatchV4A.apply`), but conversations keep its calls.
  case applyPatchV4A = "apply_patch_v4a"
  /// A call forwarded from another machine or an App's UI: one HSR host
  /// request, run as is (PLUGIN_ARCHITECTURE.md, Calls on another machine).
  case hostCall = "host_call"
  /// Runs one shell command with `/bin/bash -c` in the Work folder
  /// (BASH_MODE.md, The `bash` tool).
  case bash
  /// Runs a Swift script in the background as a monitor: each line it
  /// prints and its end reach the model as events (docs/DATA.md, Monitor
  /// scripts).
  case runMonitorScript = "run_monitor_script"
  /// Applies exact find/replace edits to the previous monitor script and
  /// runs it again as a monitor.
  case patchAndRunMonitorScript = "patch_and_run_monitor_script"
  /// Syncs an idle Work folder using its installed version-control App.
  case syncWorkspace = "sync_workspace"
  /// Opens a stream for a model request the server signed, sends it to the
  /// provider and streams the answer back (docs/apps Data, Model requests
  /// through the tunnel).
  case modelRelay = "model_relay"

  /// Whether the tool runs a monitor.
  public var isMonitor: Bool { self == .runMonitorScript || self == .patchAndRunMonitorScript }
}
