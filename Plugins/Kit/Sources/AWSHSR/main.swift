#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HSRCloudPlugins
import HarmonyHSR

// The AWS App's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): answers
// the `HSRAWS` script module by running the AWS CLI v2 (`aws`) as host
// processes with JSON output. `aws` signs in from the computer (its `AWS_*`
// environment, which the host passes only to this App's processes, and
// `~/.aws` profiles and SSO cache); values that may be secret go in a
// private input file the host writes, or on standard input, never in arguments.
HarmonyHSRPlugin.run { request in
  try AWSPlugin.handle(request.operation, payload: request.payload) { command in
    try HSRProcess.run(
      "aws", command.arguments, environment: command.environment, input: command.input,
      timeoutSeconds: command.timeoutSeconds, inputAsFile: command.inputAsFile, showsOutput: false,
      readOnly: command.readOnly)
  }
}
