import HarmonyCore

/// The worker's mutations for tunnel calls (docs/DATA.md, Tunnel). Each is
/// idempotent: running one twice leaves the same rows.
enum TunnelWorkerMutations {
  /// Adds a queued call unless it is already there.
  static func start(_ rows: HarmonyRows, _ start: TunnelCallStart) async throws {
    guard try await rows.find(start.record.key) == nil else { return }
    try await rows.save(start.record)
  }

  /// Moves a call that is not done to cancelled.
  static func cancel(_ rows: HarmonyRows, _ cancel: TunnelCallCancel) async throws {
    guard var record = try await rows.find(TunnelCallRecord.Key(owner: cancel.owner, call: cancel.call)),
          !record.state.isFinal else { return }
    record.state = .cancelled
    record.updated = cancel.at
    try await rows.save(record)
  }

  /// Adds `load.tools` to the conversation's `loadedTools`, keeping their
  /// order and skipping names already there. Answers whether the
  /// conversation exists.
  static func loadTools(_ rows: HarmonyRows, _ load: ConversationToolsLoad) async throws -> Bool {
    guard var record = try await rows.find(ConversationRecord.Key(owner: load.owner, conversation: load.conversation))
    else { return false }
    var loaded = record.loadedTools ?? []
    for tool in load.tools where !loaded.contains(tool) { loaded.append(tool) }
    guard loaded != (record.loadedTools ?? []) else { return true }
    record.loadedTools = loaded
    try await rows.save(record)
    return true
  }

  /// Sets how full the conversation's context is. Answers whether the
  /// conversation exists.
  static func useContext(_ rows: HarmonyRows, _ use: ConversationContextUse) async throws -> Bool {
    guard var record = try await rows.find(ConversationRecord.Key(owner: use.owner, conversation: use.conversation))
    else { return false }
    guard record.contextTokens != use.tokens
      || record.contextLimit != use.contextLimit
      || record.compactionTarget != use.compactionTarget else { return true }
    record.contextTokens = use.tokens
    record.contextLimit = use.contextLimit
    record.compactionTarget = use.compactionTarget
    try await rows.save(record)
    return true
  }

  /// Deletes calls that ended before `before`, and every call that can no
  /// longer be read: one such row breaks each device's list of calls, so no
  /// call to that computer would ever run. Answers how many unreadable calls
  /// it deleted.
  static func prune(_ rows: HarmonyRows, _ prune: TunnelCallsPrune) async throws -> Int {
    let unreadable = try await rows.removeUnreadable(TunnelCallRecord.self)
    for record in try await rows.all(TunnelCallRecord.self, where: [])
    where record.state.isFinal && record.updated < prune.before {
      try await rows.remove(record.key)
    }
    return unreadable
  }
}
