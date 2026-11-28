import Foundation
import HSRCloudPlugins
import HarmonyHSR

// The TCS App's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): answers
// the `HSRTCS` script module by running the `tcs` CLI as host processes.
// `tcs` signs in from the computer (`TCS_ADDRESS`, `TCS_TOKEN`, which the
// host passes only to this App's processes, or `~/.tcs/config.json`);
// bodies that may hold secrets go on standard input, never in arguments.
HarmonyHSRPlugin.run { request in
  try TCSPlugin.handle(request.operation, payload: request.payload) { command in
    try HSRProcess.run(
      "tcs", command.arguments, environment: command.environment, input: command.input,
      timeoutSeconds: command.timeoutSeconds)
  }
}
