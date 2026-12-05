import HarmonyHSR

// Only the installed Clock App can call this host capability. The local
// tunnel checks the requester and runs the same operations as alight-clock.
HarmonyHSRPlugin.run { request in
  let input = try HSRWire.decode(HSRClockRequest.self, from: request.payload)
  let result = try HSRRemoteCall.call(
    plugin: "HSR", operation: "clock." + request.operation, request: input, as: HSRCommandResult.self)
  return try HSRWire.encode(result)
}
