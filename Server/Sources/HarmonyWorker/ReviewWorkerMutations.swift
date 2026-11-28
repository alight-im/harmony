import HarmonyCore

/// The worker's mutations for code reviews (docs/REVIEW.md, The pipeline).
/// Each re-checks the review's state on the leader and is safe to run twice.
enum ReviewWorkerMutations {
  /// Sends an adapter call as a `host_call` in the review's Work folder,
  /// unless the review moved on or a call is already out.
  static func startCall(_ rows: HarmonyRows, _ start: ReviewCallStart) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: start.owner, review: start.review)),
      review.state == start.state, review.call == nil, (review.due ?? 0) <= start.at
    else { return .unchanged }
    let call = TunnelCallRecord(
      owner: start.owner, call: start.call, device: start.device, conversation: "",
      input: TunnelCallInput(tool: .hostCall, timeout: CodeReviewRecord.callTimeout, request: start.request),
      folder: start.folder, created: start.at, updated: start.at)
    if try await rows.find(call.key) == nil { try await rows.save(call) }
    review.call = start.call
    review.waiting = nil
    review.updated = start.at
    try await rows.save(review)
    return .done
  }

  /// Ends a failed adapter call: the step goes again after its retry delay,
  /// or after the fifth attempt the review fails with the call's error.
  static func callFailed(_ rows: HarmonyRows, _ failed: ReviewCallFailed) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: failed.owner, review: failed.review)),
      review.call == failed.call, !review.state.isFinal
    else { return .unchanged }
    review.call = nil
    review.attempts += 1
    review.updated = failed.at
    if review.attempts >= CodeReviewRecord.maximumAttempts {
      review.state = .failed
      review.failure = "The \(review.system) adapter failed \(review.attempts) times: \(failed.error)"
      review.due = nil
    } else {
      let delays = CodeReviewRecord.retryDelays
      review.due = failed.at + delays[min(Int(review.attempts) - 1, delays.count - 1)]
      review.waiting = "The \(review.system) adapter failed (\(failed.error)); trying again."
    }
    try await rows.save(review)
    return .done
  }

  static func wait(_ rows: HarmonyRows, _ wait: ReviewWait) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: wait.owner, review: wait.review)),
      !review.state.isFinal, review.waiting != wait.waiting
    else { return .unchanged }
    review.waiting = wait.waiting
    review.updated = wait.at
    try await rows.save(review)
    return .done
  }

  /// Stores a `requested` review's snapshot and starts every reviewer
  /// session: `reviewing`.
  static func storeSnapshot(_ rows: HarmonyRows, _ store: ReviewSnapshotStore) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: store.owner, review: store.review)),
      review.state == .requested, review.call == store.call
    else { return .unchanged }
    for start in store.sessions {
      try await startSession(start, review: review, folder: store.folder, rows: rows, at: store.at)
    }
    review.snapshot = store.snapshot
    review.revision = store.snapshot.revision
    review.title = store.snapshot.title
    review.url = store.snapshot.url
    review.sessions = store.sessions.map(\.session)
    review.state = .reviewing
    review.call = nil
    review.attempts = 0
    review.due = nil
    review.waiting = nil
    review.updated = store.at
    try await rows.save(review)
    return .done
  }

  /// Stores the reviewers' reports and starts the final review: `judging`.
  static func startJudge(_ rows: HarmonyRows, _ start: ReviewJudgeStart) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: start.owner, review: start.review)),
      review.state == .reviewing
    else { return .unchanged }
    try await startSession(start.judge, review: review, folder: start.folder, rows: rows, at: start.at)
    review.reports = start.reports
    review.sessions.append(start.judge.session)
    review.state = .judging
    review.updated = start.at
    try await rows.save(review)
    return .done
  }

  /// Sends the final review session why its answer could not be read, as
  /// its next message, once.
  static func judgeAgain(_ rows: HarmonyRows, _ again: ReviewJudgeAgain) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: again.owner, review: again.review)),
      review.state == .judging, review.judgeRetries < Int64(CodeReviewRecord.judgeRetries),
      let judge = review.sessions.first(where: { $0.role == .judge }),
      let conversation = try await rows.find(ConversationRecord.Key(owner: again.owner, conversation: judge.conversation)),
      conversation.runState == .idle
    else { return .unchanged }
    _ = try await SendMutations.record(
      SendMessage(
        command: again.command, conversation: judge.conversation, message: again.message,
        parent: conversation.activeLeaf, text: again.text, at: again.at),
      owner: again.owner, rows: rows)
    review.judgeRetries += 1
    review.updated = again.at
    try await rows.save(review)
    return .done
  }

  /// Stores the decision: `publishing`.
  static func decide(_ rows: HarmonyRows, _ decide: ReviewDecide) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: decide.owner, review: decide.review)),
      review.state == .judging
    else { return .unchanged }
    review.decision = decide.decision
    review.state = .publishing
    review.attempts = 0
    review.due = nil
    review.updated = decide.at
    try await rows.save(review)
    return .done
  }

  /// Stores what the adapter did: `published`.
  static func published(_ rows: HarmonyRows, _ store: ReviewPublishedStore) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: store.owner, review: store.review)),
      review.state == .publishing, review.call == store.call
    else { return .unchanged }
    review.publication = store.publication
    review.state = .published
    review.call = nil
    review.waiting = nil
    review.updated = store.at
    try await rows.save(review)
    return .done
  }

  /// Ends a review that is not `published` as `failed`, and cancels the
  /// adapter call it has out.
  static func fail(_ rows: HarmonyRows, _ fail: ReviewFail) async throws -> ReviewStepOutcome {
    guard var review = try await rows.find(CodeReviewRecord.Key(owner: fail.owner, review: fail.review)),
      !review.state.isFinal
    else { return .unchanged }
    if let callID = review.call,
      var call = try await rows.find(TunnelCallRecord.Key(owner: fail.owner, call: callID)),
      call.state == .queued || call.state == .running
    {
      call.state = .cancelled
      call.updated = fail.at
      try await rows.save(call)
    }
    review.state = .failed
    review.failure = fail.failure
    review.call = nil
    review.waiting = nil
    review.updated = fail.at
    try await rows.save(review)
    return .done
  }

  /// Starts one session with the records `harmony-send` writes, marked as
  /// the review's; a session whose conversation exists is already started.
  private static func startSession(
    _ start: ReviewSessionStart, review: CodeReviewRecord, folder: String, rows: HarmonyRows, at: Int64
  ) async throws {
    let key = ConversationRecord.Key(owner: review.owner, conversation: start.session.conversation)
    guard try await rows.find(key) == nil else { return }
    _ = try await SendMutations.record(
      SendMessage(
        command: start.command, conversation: start.session.conversation,
        newConversation: NewConversation(title: start.title, kind: .work, folder: folder),
        message: start.message, parent: nil, text: start.text, modelRoute: start.session.model,
        thinking: start.thinking, at: at),
      owner: review.owner, rows: rows)
    guard var conversation = try await rows.find(key) else { return }
    conversation.review = review.review
    try await rows.save(conversation)
  }
}
