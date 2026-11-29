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

}
