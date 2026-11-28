import HarmonyHSR

/// Runs an adapter's writes for one review in order, skipping those a
/// previous attempt finished, and records each as it is done.
///
/// A write that succeeds but whose record fails (or a plugin stopped between
/// the two) is written again by the next attempt: the ledger narrows a
/// retry's repeats to at most that one write, it does not remove them.
struct ReviewPublishSteps {
  let review: String
  let ledger: any ReviewPublishLedger

  /// Runs `steps[i]` for every `i` the ledger has not recorded.
  func run(_ steps: [() throws -> Void]) throws {
    var done = try ledger.completedSteps(of: review)
    while done < steps.count {
      try steps[done]()
      done += 1
      try ledger.record(done, of: review)
    }
  }
}
