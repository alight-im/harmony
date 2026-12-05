#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

// Credentials and the only mutable state (a short-lived review) stay in
// the authenticated tunnel. The host checks both the plugin and operation.
HarmonyHSRPlugin.run { request in
  try HSRRemoteCall.call(
    plugin: "HSR", operation: "mail." + request.operation, request: request.payload, as: Data.self)
}
