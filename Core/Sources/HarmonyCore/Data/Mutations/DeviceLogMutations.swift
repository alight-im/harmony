import KwiftDB

/// `harmony-device-log`: a debug build's log lines, kept until the server has
/// written them to its own log (docs/DATA.md, Device logs).
enum DeviceLogMutations {
  static let save = MutationFunction(name: HarmonyMutationName.deviceLog.rawValue, speculative: false) { run, caller, arguments in
    let owner = try caller.owner
    let batch = try Check.arguments(DeviceLogBatch.self, from: arguments)
    try Check.id(batch.device, "device")
    guard batch.entries.count <= DeviceLogBatch.maximumEntries else { throw FunctionFailure.refused("too many log lines") }
    let rows = HarmonyRows(run)
    for entry in batch.entries {
      try Check.id(entry.entry, "log line")
      guard entry.message.count + (entry.metadata?.count ?? 0) <= Check.maximumText else {
        throw FunctionFailure.refused("log line too long")
      }
      try await rows.save(DeviceLogRecord(owner: owner, device: batch.device, entry: entry))
    }
    return .number(Number(Int64(batch.entries.count)))
  }
}
