import Foundation
import Kten
import KwiftDB

/// `harmony-tunnel-device-save`, `-device-rename`, `-device-delete`,
/// `-seen`, `-call-claim` and `-call-finish` (docs/DATA.md, Tunnel).
enum TunnelMutations {
  static let saveDevice = MutationFunction(name: HarmonyMutationName.tunnelDeviceSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(TunnelDeviceSave.self, from: arguments)
    try Check.id(save.device, "device")
    let name = try checkedName(save.name)
    guard !save.keyHash.isEmpty, save.keyHash.count <= 128 else { throw FunctionFailure.refused("invalid key") }
    let rows = HarmonyRows(run)
    let existing = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: save.device))
    let cloud = save.cloud == true
    let record = TunnelDeviceRecord(
      owner: owner, device: save.device, name: name, platform: save.platform, keyHash: save.keyHash,
      seen: existing?.seen, created: existing?.created ?? save.at,
      // A computer saved as Cloud stays Cloud: it may not turn into one that
      // reaches custom endpoints from inside the Cloud's network.
      cloud: cloud || existing?.cloud == true ? true : nil)
    try await rows.save(record)
    if cloud { try await CloudComputerPlace.settle(record, rows: rows) }
    return try Check.answer(TunnelDevice(record))
  }

  static let renameDevice = MutationFunction(name: HarmonyMutationName.tunnelDeviceRename.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let rename = try Check.arguments(TunnelDeviceRename.self, from: arguments)
    let name = try checkedName(rename.name)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: rename.device)) else {
      throw FunctionFailure.refused("no computer \(rename.device)")
    }
    record.name = name
    try await rows.save(record)
    return try Check.answer(TunnelDevice(record))
  }

  /// `name` without surrounding space, refused when empty or too long.
  private static func checkedName(_ name: String) throws -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.count <= 200 else { throw FunctionFailure.refused("invalid name") }
    return trimmed
  }

  static let deleteDevice = MutationFunction(name: HarmonyMutationName.tunnelDeviceDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(TunnelDeviceTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    for call in try await rows.all(TunnelCallRecord.self, where: [.equals("owner", owner), .equals("device", target.device)]) {
      try await rows.remove(call.key)
    }
    try await rows.remove(TunnelDeviceRecord.Key(owner: owner, device: target.device))
    try await rows.removeEndpoints(of: owner, on: target.device)
    try await BotPlace.move(from: target.device, to: nil, owner: owner, rows: rows)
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
    // Unlike the tools, cleared by an agent that does not say it: one rolled
    // back to before mounts must not be asked for them.
    record.mounts = seen.mounts
    record.limitsBots = seen.limitsBots
    record.customEndpoints = seen.customEndpoints
    if let keptMounts = seen.keptMounts { record.keptMounts = keptMounts }
    if let hostTools = seen.hostTools { record.hostTools = hostTools }
    if let missingTools = seen.missingTools { record.missingTools = missingTools }
    try await rows.save(record)
    return .bool(true)
  }

  /// Only the server decides a claim: a computer syncs its calls but not the
  /// conversations a claim is checked against, so it must not guess the answer.
  static let claimCall = MutationFunction(name: HarmonyMutationName.tunnelCallClaim.rawValue, speculative: false) {
    run, caller, arguments in
    let owner = try caller.owner
    let claim = try Check.arguments(TunnelCallClaim.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(TunnelCallRecord.Key(owner: owner, call: claim.call)),
          record.state == .queued else { return .null }
    // A button the person gave up waiting on must not run later, also when
    // their app closed before it could say so.
    if record.input.pressed == true, claim.at - record.created > TunnelCallInput.longestPressWait {
      let answer = try KtenEncoder().encode(["error": "The computer did not take it in time."])
      record.state = .done
      record.output = answer.base64EncodedString()
      record.updated = claim.at
      try await rows.save(record)
      return .null
    }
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
      ? finish.output
      : LaunchedSkill.answer(TunnelCallRecord.clipped(finish.output), launching: finish.skills ?? [])
    record.loaded = finish.loaded
    record.shown = try finish.shown.flatMap(ShownList.fitted)
    for list in (record.shown ?? []).indices {
      record.shown?[list].source = ShownList.Source(call: record.call, list: list)
    }
    record.updated = finish.at
    try await rows.save(record)
    if record.input.tool == TunnelTool.mountWorkspace.rawValue {
      try await MountLifecycle.made(record, failed: finish.failed, at: finish.at, rows: rows)
    }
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
      try await MonitorEvents.showed(lines, by: record, at: progress.at, rows: rows)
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
    // Listing folders is the app's own function's, never a forwarded request's.
    guard !FolderListing.matches(relay.request) else {
      throw FunctionFailure.refused("folders are not listed by a forwarded call")
    }
    // A folder's instructions are the reply run's to ask for.
    guard !FolderInstructions.matches(relay.request) else {
      throw FunctionFailure.refused("folder instructions are not read by a forwarded call")
    }
    let rows = HarmonyRows(run)
    // A Bot's scripts, and its tasks' and their sub-agents', stay on the
    // computer the person chose (docs/DATA.md, Bots).
    var asking = [relay.conversation]
    if let source = relay.source {
      asking.append(try await rows.find(TunnelCallRecord.Key(owner: owner, call: source))?.conversation)
    }
    for case let conversation? in asking where !conversation.isEmpty {
      if try await BotPlace.isBots(conversation, owner: owner, rows: rows) {
        throw FunctionFailure.refused("A Bot works only on its own computer, not on another machine.")
      }
    }
    let devices = try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
    guard let device = devices.first(where: { $0.machine == relay.machine }) else {
      throw FunctionFailure.refused("no machine \(relay.machine)")
    }
    guard device.isOnline(at: relay.at) else { throw FunctionFailure.refused("\(device.name) is offline.") }
    let folder = try await workFolder(of: relay.conversation, on: device, owner: owner, rows: rows)
    // A forwarded call is made for whoever the call that forwards it was
    // made for: sending it on to another machine changes nothing about that.
    var input = TunnelCallInput(tool: .hostCall, timeout: relay.timeout, request: relay.request)
    if VideoWorkCall.matches(relay.request) || FileWorkCall.matches(relay.request) {
      // Only a signed-in account can open the picker. A script relay
      // never receives a new requester, even if it supplies this marker.
      guard relay.source == nil, !device.isCloud, let id = relay.conversation,
            let chat = try await rows.find(ConversationRecord.Key(owner: owner, conversation: id)),
            WorkToolboxAccess.permits(chat, owner: owner, conversation: id, device: device.device, folder: folder)
      else { throw FunctionFailure.refused("Choose a personal Work conversation on its paired computer.") }
      if FileWorkCall.matches(relay.request) { _ = try FileWorkCall.decode(relay.request) }
      else { _ = try VideoWorkCall.decode(relay.request) }
      input.requester = TunnelCallRequester.account.rawValue
    } else if let source = relay.source {
      input.requester = try await rows.find(TunnelCallRecord.Key(owner: owner, call: source))?.requester?.rawValue
    }
    try await rows.save(TunnelCallRecord(
      owner: owner, call: relay.call, device: device.device, conversation: relay.conversation ?? "",
      input: input, folder: folder, created: relay.at, updated: relay.at))
    return .text(relay.call)
  }

  /// The Work folder `conversation` has on `device`, for a call sent there
  /// from elsewhere; empty when it has none there.
  private static func workFolder(
    of conversation: String?, on device: TunnelDeviceRecord, owner: String, rows: HarmonyRows
  ) async throws -> String {
    guard let id = conversation,
      let conversation = try await rows.find(ConversationRecord.Key(owner: owner, conversation: id)),
      let path = conversation.folder
    else { return "" }
    let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
    // A mount counts only on the computer that made it, which a Cloud
    // conversation names as none.
    let place = conversation.device == nil && device.isCloud ? nil : device.device
    let has = folders.contains { $0.device == device.device && $0.path == path }
      || (conversation.mount?.made != nil && conversation.mayWork(in: path, on: place, folders: []))
    return has ? path : ""
  }

  /// Queues the app's listing of a folder on one of the caller's computers:
  /// a call with no conversation and no requester, which scripts and models
  /// cannot make. Answers the call id.
  static let folders = MutationFunction(name: HarmonyMutationName.tunnelFolders.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let listing = try Check.arguments(TunnelFolderList.self, from: arguments)
    try Check.id(listing.call, "call")
    guard listing.path.map({ $0.utf8.count <= 4096 }) != false else {
      throw FunctionFailure.refused("the path is too long")
    }
    let rows = HarmonyRows(run)
    guard let device = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: listing.device)) else {
      throw FunctionFailure.refused("no computer \(listing.device)")
    }
    guard device.isOnline(at: listing.at) else { throw FunctionFailure.refused("\(device.name) is offline.") }
    let request = try FolderListing.encode(FolderListing.Request(path: listing.path, checkOnly: listing.checkOnly))
    try await rows.save(TunnelCallRecord(
      owner: owner, call: listing.call, device: device.device, conversation: "",
      input: TunnelCallInput(tool: .hostCall, timeout: FolderListing.seconds, request: request), folder: "",
      created: listing.at, updated: listing.at))
    return .text(listing.call)
  }

  /// Makes the call of a button in a list one of the caller's scripts showed
  /// (docs/DATA.md, Buttons in lists): the call stored with the script, for
  /// whoever that script ran for, in its folder. Answers the call id.
  static let pressAction = MutationFunction(name: HarmonyMutationName.tunnelShownPress.rawValue, speculative: false) {
    run, caller, arguments in
    let owner = try caller.owner
    let press = try Check.arguments(ShownActionPress.self, from: arguments)
    try Check.id(press.call, "call")
    let rows = HarmonyRows(run)
    guard try await rows.find(TunnelCallRecord.Key(owner: owner, call: press.call)) == nil else {
      throw FunctionFailure.refused("there is already a call \(press.call)")
    }
    guard let script = try await rows.find(TunnelCallRecord.Key(owner: owner, call: press.source.call)),
      let action = script.button(press), let request = action.request
    else { throw FunctionFailure.refused("this list is no longer kept; ask for it again") }
    // Listing folders is the app's own function's, never a script's request's.
    guard !FolderListing.matches(request) else {
      throw FunctionFailure.refused("folders are not listed by a button")
    }
    guard !FolderInstructions.matches(request) else {
      throw FunctionFailure.refused("folder instructions are not read by a button")
    }
    guard var device = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: script.device)) else {
      throw FunctionFailure.refused("the computer this list came from is gone")
    }
    var folder = script.folder
    if action.machine != device.machine {
      let machine = action.machine
      if script.requester == .bot || script.requester == nil {
        throw FunctionFailure.refused("A Bot works only on its own computer, not on another machine.")
      }
      let devices = try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
      guard let other = devices.first(where: { $0.machine == machine }) else {
        throw FunctionFailure.refused("no machine \(machine)")
      }
      device = other
      folder = try await workFolder(of: script.conversation, on: other, owner: owner, rows: rows)
    }
    guard device.isOnline(at: press.at) else { throw FunctionFailure.refused("\(device.name) is offline.") }
    var input = TunnelCallInput(tool: .hostCall, request: request)
    input.requester = script.requester?.rawValue
    input.pressed = true
    try await rows.save(TunnelCallRecord(
      owner: owner, call: press.call, device: device.device, conversation: script.conversation,
      input: input, folder: folder, created: press.at, updated: press.at))
    return .text(press.call)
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
    // Only a session signed in as the account reaches this function.
    var input = TunnelCallInput(tool: .runScript, script: request.script, timeout: request.timeout)
    input.requester = TunnelCallRequester.account.rawValue
    try await rows.save(TunnelCallRecord(
      owner: owner, call: request.call, device: device.device, conversation: "",
      input: input, folder: request.folder, created: request.at, updated: request.at))
    return .text(request.call)
  }
}
