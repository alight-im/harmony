import KwiftDB

/// `harmony-cloud-set` (docs/DATA.md, Where a conversation works).
enum CloudComputerMutations {
  /// Records what the caller wants of their Cloud; the server's Cloud worker
  /// makes the sandbox match. Asking for what is already settled changes
  /// nothing, so a repeated call is harmless.
  static let set = MutationFunction(name: HarmonyMutationName.cloudSet.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let input = try Check.arguments(CloudComputerSet.self, from: arguments)
    let rows = HarmonyRows(run)
    var record = try await rows.find(CloudComputerRecord.Key(owner: owner))
      ?? CloudComputerRecord(owner: owner, desired: input.desired, updated: input.at)
    record.desired = input.desired
    record.error = nil
    record.work = record.isSettled ? CloudComputerRecord.settledWork : CloudComputerRecord.pendingWork
    record.updated = input.at
    try await rows.save(record)
    return try Check.answer(record.state)
  }
}
