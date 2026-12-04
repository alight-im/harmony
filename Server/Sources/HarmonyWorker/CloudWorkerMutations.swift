import HarmonyCore

/// What the Cloud worker writes after acting on an account's sandbox
/// (docs/DATA.md, Where a conversation works).
public struct CloudComputerUpdate: Codable, Sendable, Equatable {
  public var owner: String
  /// The desire the worker acted on; a newer one keeps the row's work pending.
  public var desired: CloudComputerDesire
  public var state: CloudComputerState
  public var sandbox: String?
  public var error: String?
  public var at: Int64

  public init(
    owner: String, desired: CloudComputerDesire, state: CloudComputerState, sandbox: String?, error: String?,
    at: Int64
  ) {
    self.owner = owner
    self.desired = desired
    self.state = state
    self.sandbox = sandbox
    self.error = error
    self.at = at
  }
}

/// The server asking for an account's Cloud to run: a reply on Cloud needs
/// it, and a person's Cloud is made on first use.
public struct CloudComputerWant: Codable, Sendable, Equatable {
  public var owner: String
  public var at: Int64

  public init(owner: String, at: Int64) {
    self.owner = owner
    self.at = at
  }
}

/// The worker's mutations for Cloud computers. Each is idempotent.
enum CloudWorkerMutations {
  /// Records where the worker left the sandbox. The row settles only when
  /// the person has not asked for something else meanwhile.
  static func update(_ rows: HarmonyRows, _ update: CloudComputerUpdate) async throws {
    var record = try await rows.find(CloudComputerRecord.Key(owner: update.owner))
      ?? CloudComputerRecord(owner: update.owner, desired: update.desired, updated: update.at)
    record.state = update.state
    record.sandbox = update.state == .none ? nil : (update.sandbox ?? record.sandbox)
    record.error = update.error
    let current = record.desired == update.desired
    record.work = current && (record.isSettled || update.state == .failed)
      ? CloudComputerRecord.settledWork : CloudComputerRecord.pendingWork
    record.updated = max(record.updated, update.at)
    try await rows.save(record)
  }

  /// Asks for the account's Cloud to run unless that is already on its way.
  static func want(_ rows: HarmonyRows, _ want: CloudComputerWant) async throws {
    guard var record = try await rows.find(CloudComputerRecord.Key(owner: want.owner)) else {
      try await rows.save(CloudComputerRecord(owner: want.owner, desired: .running, state: .starting, updated: want.at))
      return
    }
    // Called when the Cloud's tunnel is offline, so a row that reads
    // `running` may be stale (ACS pauses an idle sandbox): only a change
    // already on its way is left alone.
    guard !(record.desired == .running && record.work == CloudComputerRecord.pendingWork) else { return }
    record.desired = .running
    // On its way again: a failure from before is no longer the answer.
    record.state = .starting
    record.error = nil
    record.work = CloudComputerRecord.pendingWork
    record.updated = want.at
    try await rows.save(record)
  }
}
