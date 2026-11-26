import KwiftDB

/// `harmony-recording-start` and `harmony-recording-stop`: the account's
/// context export sessions (docs/DATA.md, Context export).
enum RecordingMutations {
  static let start = MutationFunction(name: HarmonyMutationName.recordingStart.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let start = try Check.arguments(RecordingStart.self, from: arguments)
    try Check.id(start.session, "session")
    let rows = HarmonyRows(run)
    let account = try await rows.find(AccountRecord.Key(owner: owner))
    let plans = try await rows.all(PlanRecord.self, where: [])
    guard AccountStanding(account: account, custom: plans).allows(.contextExport) else {
      throw FunctionFailure.refused("Your plan doesn't include context export.")
    }
    if let row = try await rows.find(RecordingRecord.Key(owner: owner)), row.recording {
      return try Check.answer(row.session ?? start.session)
    }
    try await rows.save(RecordingRecord(owner: owner, started: start.at, session: start.session, updated: start.at))
    return try Check.answer(start.session)
  }

  static let stop = MutationFunction(name: HarmonyMutationName.recordingStop.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let stop = try Check.arguments(RecordingStop.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var row = try await rows.find(RecordingRecord.Key(owner: owner)), row.recording else {
      return .bool(false)
    }
    row.started = 0
    row.updated = stop.at
    try await rows.save(row)
    return .bool(true)
  }
}
