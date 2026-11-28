import Foundation
import HSRCloudPlugins
import HarmonyHSR

// The ACS App's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): answers
// the `HSRACS` script module by running the `acs` CLI as host processes.
// `acs` signs in from the computer (`ACS_ADDRESS`, `ACS_TOKEN`, which the
// host passes only to this App's processes, or `~/.acs/config.json`);
// bodies that may hold secrets go on standard input, never in arguments.
HarmonyHSRPlugin.run { request in
  try ACSPlugin.handle(request.operation, payload: request.payload) { command in
    try HSRProcess.run(
      HSRACSCommandLine.executable, command.arguments, environment: command.environment, input: command.input,
      timeoutSeconds: command.timeoutSeconds)
  }
}
