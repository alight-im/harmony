import HarmonyHSR

// Only validated, named operations can cross into this host capability.
HarmonyHSRPlugin.run { request in
  let input = try HSRWire.decode(HSRVideoRequest.self, from: request.payload)
  try input.validate(operation: request.operation)
  if request.operation == "inspect" {
    let info = try HSRRemoteCall.call(plugin: "HSR", operation: "video.inspect", request: input, as: HSRVideoInfo.self)
    return try HSRWire.encode(info)
  }
  let file = try HSRRemoteCall.call(
    plugin: "HSR", operation: "video." + request.operation, request: input, as: HSRVideoOutput.self)
  return try HSRWire.encode(file)
}
