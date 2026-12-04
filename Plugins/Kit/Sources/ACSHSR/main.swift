#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HSRCloudPlugins
import HarmonyHSR

// Only this enabled App may ask the host to send an ACS request.
// No credential or executable is available to the guest.
HarmonyHSRPlugin.run { request in
  try ACSPlugin.handle(request.operation, payload: request.payload) { operation, input in
    try HSRRemoteCall.call(plugin: "HSR", operation: "acs." + operation, request: input, as: Data.self)
  }
}
