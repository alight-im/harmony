import HarmonyHSR

HarmonyHSRPlugin.run { request in
  let input = try HSRWire.decode(HSRBoardRequest.self, from: request.payload)
  let result = try HSRRemoteCall.call(
    plugin: "HSR", operation: "boards." + request.operation, request: input,
    on: nil, as: HSRCommandResult.self)
  return try HSRWire.encode(result)
}
