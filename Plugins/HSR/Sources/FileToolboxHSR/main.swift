import HarmonyHSR

HarmonyHSRPlugin.run { request in
  let input = try HSRWire.decode(HSRFileToolboxRequest.self, from: request.payload)
  try input.validate(operation: request.operation)
  if request.operation == "formats" {
    let formats = try HSRRemoteCall.call(
      plugin: "HSR", operation: "fileToolbox.formats", request: input, as: [String].self)
    return try HSRWire.encode(formats)
  }
  if request.operation == "inspect" {
    let info = try HSRRemoteCall.call(plugin: "HSR", operation: "fileToolbox.inspect", request: input, as: HSRFileInfo.self)
    return try HSRWire.encode(info)
  }
  let file = try HSRRemoteCall.call(
    plugin: "HSR", operation: "fileToolbox." + request.operation, request: input, as: HSRFileOutput.self)
  return try HSRWire.encode(file)
}
