#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

// The authenticated tunnel owns both the reviews and the account client.
HarmonyHSRPlugin.run { request in
  try HSRRemoteCall.call(
    plugin: "HSR", operation: "alightAccount." + request.operation, request: request.payload, as: Data.self)
}
