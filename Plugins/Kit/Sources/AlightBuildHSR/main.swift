#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

// Alight Build's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): runs
// the machine's `alight` command line for the `HSRAlightBuild` script
// module, as host processes, with arguments as an array, never a shell.
HarmonyHSRPlugin.run { request in
  let invocation: AlightBuildInvocation
  if request.operation == "test" {
    invocation = try .test(HSRWire.decode(HSRAlightTestRequest.self, from: request.payload))
  } else {
    let input = try HSRWire.decode(HSRAlightBuildRequest.self, from: request.payload)
    invocation = try .make(operation: request.operation, request: input)
  }
  return try HSRWire.encode(HSRProcess.run("alight", invocation.arguments, timeoutSeconds: invocation.timeoutSeconds, readOnly: request.operation == "list"))
}
