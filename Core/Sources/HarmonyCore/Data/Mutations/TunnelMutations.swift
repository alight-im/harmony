import Foundation
import KwiftDB

/// `harmony-tunnel-device-save`, `-device-delete`, `-seen`, `-call-claim`
/// and `-call-finish` (docs/DATA.md, Tunnel).
enum TunnelMutations {
  static let saveDevice = MutationFunction(name: HarmonyMutationName.tunnelDeviceSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(TunnelDeviceSave.self, from: arguments)
    try Check.id(save.device, "device")
    let name = save.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.count <= 200 else { throw FunctionFailure.refused("invalid name") }
    guard !save.keyHash.isEmpty, save.keyHash.count <= 128 else { throw FunctionFailure.refused("invalid key") }
    let rows = HarmonyRows(run)
    let existing = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: save.device))
    let cloud = save.cloud == true
    let record = TunnelDeviceRecord(
      owner: owner, device: save.device, name: name, platform: save.platform, keyHash: save.keyHash,
      seen: existing?.seen, created: existing?.created ?? save.at, cloud: cloud ? true : nil)
    try await rows.save(record)
    if cloud { try await CloudComputerPlace.settle(record, rows: rows) }
    return try Check.answer(TunnelDevice(record))
  }

  static let deleteDevice = MutationFunction(name: HarmonyMutationName.tunnelDeviceDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(TunnelDeviceTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    for call in try await rows.all(TunnelCallRecord.self, where: [.equals("owner", owner), .equals("device", target.device)]) {
      try await rows.remove(call.key)
    }
    try await rows.remove(TunnelDeviceRecord.Key(owner: owner, device: target.device))
    return .bool(true)
  }

  static let seen = MutationFunction(name: HarmonyMutationName.tunnelSeen.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let seen = try Check.arguments(TunnelSeen.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: seen.device)) else {
      return .bool(false)
    }
    record.seen = seen.at
    if let hostTools = seen.hostTools { record.hostTools = hostTools }
    if let missingTools = seen.missingTools { record.missingTools = missingTools }
    try await rows.save(record)
    return .bool(true)
  }

  static let claimCall = MutationFunction(name: HarmonyMutationName.tunnelCallClaim.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let claim = try Check.arguments(TunnelCallClaim.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(TunnelCallRecord.Key(owner: owner, call: claim.call)),
          record.state == .queued else { return .null }
    if record.input.tool == TunnelTool.syncWorkspace.rawValue {
      let conversation = try await rows.find(ConversationRecord.Key(owner: owner, conversation: record.conversation))
      guard let conversation, try await WorkspaceSyncEligibility.allows(conversation, rows: rows, excludingCall: record.call) else {
        record.state = .cancelled
        record.updated = claim.at
        try await rows.save(record)
        return .null
      }
    }
    record.state = .running
    record.updated = claim.at
    try await rows.save(record)
    return try Check.answer(record)
  }

  static let finishCall = MutationFunction(name: HarmonyMutationName.tunnelCallFinish.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let finish = try Check.arguments(TunnelCallFinish.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(TunnelCallRecord.Key(owner: owner, call: finish.call)),
          record.state == .running else { return .bool(false) }
    record.state = .done
    // A forwarded call's output is the HSR answer, read by its caller, not
    // the model: it is never cut.
    record.output = record.input.tool == TunnelTool.hostCall.rawValue
      ? finish.output : TunnelCallRecord.clipped(finish.output)
    record.loaded = finish.loaded
    record.updated = finish.at
    try await rows.save(record)
    if record.isMonitor {
      try await MonitorEvents.ended(record, output: record.output ?? "", at: finish.at, rows: rows)
    } else if record.input.tool == TunnelTool.syncWorkspace.rawValue {
      let failed = finish.failed ?? true
      let event = ConversationEvent(
        event: "workspace-sync:\(record.call)", kind: .workspaceSync, source: record.call,
        text: finish.output, failed: failed ? true : nil, at: finish.at)
      _ = try await ConversationEventDelivery.deliver(event, to: record.conversation, owner: owner, rows: rows)
    }
    return .bool(true)
  }

  /// Sets a running call's live output, its last
  /// ``TunnelCallRecord/liveOutputLimit`` characters (docs/DATA.md,
  /// Background jobs); answers false for a call that is not running.
  static let progress = MutationFunction(name: HarmonyMutationName.tunnelCallProgress.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let progress = try Check.arguments(TunnelCallProgress.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(TunnelCallRecord.Key(owner: owner, call: progress.call)),
          record.state == .running else { return .bool(false) }
    if record.isMonitor, let sequence = progress.sequence {
      guard sequence >= 0 else { throw FunctionFailure.refused("invalid monitor progress sequence") }
      if let committed = record.monitorSequence, sequence <= committed { return .bool(true) }
      record.monitorSequence = sequence
    }
    record.output = String(progress.output.suffix(TunnelCallRecord.liveOutputLimit))
    record.updated = progress.at
    try await rows.save(record)
    if record.isMonitor, let lines = progress.lines, !lines.isEmpty {
      try await MonitorEvents.printed(lines, by: record, at: progress.at, rows: rows)
    }
    return .bool(true)
  }

  /// Stops one of the caller's calls that is queued or running: it becomes
  /// `cancelled` and its computer stops it (docs/DATA.md, Background jobs).
  /// Answers false for a call that had already ended.
  static let stopJob = MutationFunction(name: HarmonyMutationName.tunnelJobStop.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let stop = try Check.arguments(TunnelJobStop.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(TunnelCallRecord.Key(owner: owner, call: stop.call)),
          record.state == .queued || record.state == .running else { return .bool(false) }
    record.state = .cancelled
    record.updated = stop.at
    try await rows.save(record)
    if record.isMonitor {
      try await MonitorEvents.stopped(record, by: "the person", at: stop.at, rows: rows)
    }
    return .bool(true)
  }

  /// Adds a forwarded call (`host_call`) for one of the caller's machines,
  /// in the Work folder the conversation has on it (none when it has none
  /// there), and answers the call id (docs/DATA.md, Tunnel).
  static let relay = MutationFunction(name: HarmonyMutationName.tunnelRelay.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let relay = try Check.arguments(TunnelRelay.self, from: arguments)
    try Check.id(relay.call, "call")
    guard relay.request.count <= 256 * 1024 else { throw FunctionFailure.refused("the request is too large") }
    let rows = HarmonyRows(run)
    let devices = try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
    guard let device = devices.first(where: { $0.machine == relay.machine }) else {
      throw FunctionFailure.refused("no machine \(relay.machine)")
    }
    guard device.isOnline(at: relay.at) else { throw FunctionFailure.refused("\(device.name) is offline.") }
    var folder = ""
    if let id = relay.conversation,
      let conversation = try await rows.find(ConversationRecord.Key(owner: owner, conversation: id)),
      let path = conversation.folder
    {
      let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
      if folders.contains(where: { $0.device == device.device && $0.path == path }) { folder = path }
    }
    try await rows.save(TunnelCallRecord(
      owner: owner, call: relay.call, device: device.device, conversation: relay.conversation ?? "",
      input: TunnelCallInput(tool: .hostCall, timeout: relay.timeout, request: relay.request), folder: folder,
      created: relay.at, updated: relay.at))
    return .text(relay.call)
  }

  /// Queues a `run_script` call on one of the caller's computers in one of
  /// its Work folders there, with no conversation; the computer's agent runs
  /// it like a Work reply's script and writes its output to the call.
  static let runScript = MutationFunction(name: HarmonyMutationName.tunnelScriptRun.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let request = try Check.arguments(TunnelScriptRun.self, from: arguments)
    try Check.id(request.call, "call")
    guard !request.script.isEmpty, request.script.count <= Check.maximumText else {
      throw FunctionFailure.refused("the script is empty or too large")
    }
    let rows = HarmonyRows(run)
    guard let device = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: request.device)) else {
      throw FunctionFailure.refused("no computer \(request.device)")
    }
    guard device.isOnline(at: request.at) else { throw FunctionFailure.refused("\(device.name) is offline.") }
    let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
    guard folders.contains(where: { $0.device == device.device && $0.path == request.folder }) else {
      throw FunctionFailure.refused("\(request.folder) is not a Work folder on \(device.name)")
    }
    try await rows.save(TunnelCallRecord(
      owner: owner, call: request.call, device: device.device, conversation: "",
      input: TunnelCallInput(tool: .runScript, script: request.script, timeout: request.timeout), folder: request.folder,
      created: request.at, updated: request.at))
    return .text(request.call)
  }
}
