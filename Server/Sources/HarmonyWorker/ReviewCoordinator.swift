import Foundation
import Kten
import HarmonyCore
import KwiftDB
import Logging

/// Runs Harmony's code reviews (docs/REVIEW.md, The pipeline; docs/DATA.md,
/// Worker, Code reviews): fetches each requested change through its adapter,
/// starts the reviewer sessions, then the final review, applies the
/// decision's rules and publishes the decision through the adapter.
///
/// Every instance runs one. Reads come from this instance's copy and only
/// suggest what to do; every write is a `harmony-review-*` worker mutation
/// that re-checks the review's state on the leader.
public struct ReviewCoordinator: Sendable {
  /// How often it looks.
  public static let interval: Duration = .seconds(5)

  static let logger = Logger(label: "harmony.review")

  let server: SyncServer
  let database: Database
  private let messages: ReviewMessages
  private let now: @Sendable () -> Int64

  public init(server: SyncServer, database: Database, now: @escaping @Sendable () -> Int64) throws {
    self.server = server
    self.database = database
    self.messages = try ReviewMessages()
    self.now = now
  }

  /// Looks every ``interval`` until cancelled.
  public func run() async {
    while !Task.isCancelled {
      do { try await pass() } catch {
        Self.logger.error("code review pass failed", metadata: ["error": "\(error)"])
      }
      do { try await Task.sleep(for: Self.interval) } catch {
        Self.logger.notice("code reviews stop: \(error)")
        return
      }
    }
  }

  /// One look at every review that is not finished.
  func pass() async throws {
    let reviews = try await WorkerReads.read(database) { rows in
      var open: [CodeReviewRecord] = []
      for state in CodeReviewRecord.State.allCases where !state.isFinal {
        open += try await rows.all(CodeReviewRecord.self, where: [.equals("state", state)])
      }
      return open
    }
    for review in reviews {
      do { try await advance(review, at: now()) } catch {
        Self.logger.error("code review step failed", metadata: metadata(review).merging(
          ["error": "\(error)"], uniquingKeysWith: { $1 }))
      }
    }
  }

  /// Takes `review` one step further when it can.
  private func advance(_ review: CodeReviewRecord, at time: Int64) async throws {
    if review.created + CodeReviewRecord.longestReview < time {
      return try await fail(review, "The review took longer than 6 hours.", at: time)
    }
    if let call = review.call { return try await follow(review, call: call, at: time) }
    guard (review.due ?? 0) <= time else { return }
    switch review.state {
    case .requested:
      if let origin = review.origin { return try await hookSnapshot(review, origin: origin, at: time) }
      try await sendCall(review, .snapshot, request: review.reference, at: time)
    case .reviewing:
      try await judgeWhenReviewed(review, at: time)
    case .judging:
      try await decideWhenJudged(review, at: time)
    case .publishing:
      guard let decision = review.decision, let revision = review.revision else {
        return try await fail(review, "The review has no decision to publish.", at: time)
      }
      let titles = try await sessionTitles(review)
      if let origin = review.origin {
        return try await hookPublish(review, origin: origin, revision: revision, decision: decision, sessions: titles, at: time)
      }
      try await sendCall(review, .publish, request: ReviewPublishing(
        review: review.review, reference: review.reference, revision: revision, decision: decision,
        sessions: titles), at: time)
    case .published, .failed:
      break
    }
  }

  // MARK: Adapter calls

  /// Sends an adapter call to the Work folder's computer, or records why it
  /// waits.
  private func sendCall(
    _ review: CodeReviewRecord, _ operation: ReviewAdapterRequest.Operation, request: some Encodable, at time: Int64
  ) async throws {
    let (folder, device, system) = try await WorkerReads.read(database) { rows in
      let folder = try await rows.find(WorkFolderRecord.Key(owner: review.owner, folder: review.folder))
      var device: TunnelDeviceRecord?
      if let id = folder?.device { device = try await rows.find(TunnelDeviceRecord.Key(owner: review.owner, device: id)) }
      let system = try await VersionControlRegistry.system(review.system, owner: review.owner, rows: rows)
      return (folder, device, system)
    }
    guard let folder, let device else {
      return try await fail(review, "The review's Work folder is gone, or is not on a computer.", at: time)
    }
    guard let system else {
      return try await fail(review, "No enabled App adapts \(review.system) for code review.", at: time)
    }
    guard device.isOnline(at: time) else {
      return try await wait(review, "\(device.name) is offline; the review goes on when it is back.", at: time)
    }
    try await server.call(.reviewCallStart, ReviewCallStart(
      owner: review.owner, review: review.review, state: review.state,
      call: "review-\(review.review)-\(review.state.rawValue)-\(review.attempts + 1)",
      device: device.device, folder: folder.path,
      request: try KtenEncoder().encode(ReviewAdapterRequest(app: system.app, operation: operation, request: request)),
      at: time), answer: ReviewStepOutcome.self)
  }

  /// Follows the adapter call out to its end.
  private func follow(_ review: CodeReviewRecord, call callID: String, at time: Int64) async throws {
    let call = try await WorkerReads.read(database) { rows in
      try await rows.find(TunnelCallRecord.Key(owner: review.owner, call: callID))
    }
    switch call?.state {
    case .done?:
      do {
        switch review.state {
        case .requested:
          let snapshot = try ReviewAdapterRequest.answer(ChangeSnapshot.self, inOutput: call?.output)
          try await startReviewers(review, snapshot: snapshot, call: callID, at: time)
        case .publishing:
          let publication = try ReviewAdapterRequest.answer(ReviewPublication.self, inOutput: call?.output)
          try await server.call(.reviewPublished, ReviewPublishedStore(
            owner: review.owner, review: review.review, call: callID, publication: publication, at: time),
            answer: ReviewStepOutcome.self)
          Self.logger.info("code review published", metadata: metadata(review).merging(
            ["outcome": "\(publication.outcome.rawValue)", "note": "\(publication.note)"], uniquingKeysWith: { $1 }))
        case .reviewing, .judging, .published, .failed:
          return
        }
      } catch let refusal as ReviewRefusal {
        try await callFailed(review, call: callID, refusal.reason, at: time)
      }
    case .cancelled?:
      try await callFailed(review, call: callID, "The call was cancelled on the computer.", at: time)
    case nil:
      try await callFailed(review, call: callID, "The call is gone.", at: time)
    case .queued?, .running?:
      guard review.updated + (CodeReviewRecord.callTimeout + 60) * 1_000 < time else { return }
      try await server.call(.tunnelCallCancel, TunnelCallCancel(owner: review.owner, call: callID, at: time))
      try await callFailed(review, call: callID,
        "The computer did not answer within \(CodeReviewRecord.callTimeout) seconds.", at: time)
    }
  }

  private func callFailed(_ review: CodeReviewRecord, call: String, _ error: String, at time: Int64) async throws {
    Self.logger.warning("code review adapter call failed", metadata: metadata(review).merging(
      ["call": "\(call)", "error": "\(error)"], uniquingKeysWith: { $1 }))
    try await server.call(.reviewCallFailed, ReviewCallFailed(
      owner: review.owner, review: review.review, call: call, error: error, at: time), answer: ReviewStepOutcome.self)
  }

  // MARK: Sessions

  /// Checks the snapshot and starts one session per reviewer.
  func startReviewers(
    _ review: CodeReviewRecord, snapshot: ChangeSnapshot, call: String?, at time: Int64
  ) async throws {
    do throws(ReviewRefusal) {
      try snapshot.validate()
      guard snapshot.reference == review.reference else {
        throw ReviewRefusal("The adapter answered another change: \(snapshot.reference.label).")
      }
    } catch {
      return try await fail(review, error.reason, at: time)
    }
    let folder = try await folderPath(review)
    var starts: [ReviewSessionStart] = []
    for (index, choice) in review.reviewers.enumerated() {
      let number = index + 1
      starts.append(ReviewSessionStart(
        session: ReviewSession(conversation: Self.newID(), role: .reviewer, number: number, model: choice.model),
        title: ReviewMessages.reviewerTitle(snapshot.title, number: number, count: review.reviewers.count, model: choice.model),
        command: Self.newID(), message: Self.newID(),
        text: try messages.reviewer(snapshot, number: number, count: review.reviewers.count),
        thinking: choice.thinking))
    }
    try await server.call(.reviewSnapshot, ReviewSnapshotStore(
      owner: review.owner, review: review.review, call: call, snapshot: snapshot, folder: folder, sessions: starts,
      at: time), answer: ReviewStepOutcome.self)
    Self.logger.info("code review started", metadata: metadata(review).merging(
      ["revision": "\(snapshot.revision)", "reviewers": "\(starts.count)"], uniquingKeysWith: { $1 }))
  }

  /// Once every reviewer session is idle, reads their reviews and starts
  /// the final review.
  private func judgeWhenReviewed(_ review: CodeReviewRecord, at time: Int64) async throws {
    guard let snapshot = review.snapshot else { return try await fail(review, "The review has no snapshot.", at: time) }
    let reviewers = review.sessions.filter { $0.role == .reviewer }
    var reports: [ReviewerReport] = []
    for session in reviewers {
      switch try await ending(of: session, review: review) {
      case .working: return
      case .stopped(let title): return try await fail(review, "Stopped by the person in \(title).", at: time)
      case .gone: return try await fail(review, "Review \(session.number)'s session was deleted.", at: time)
      case .failed(let reason): reports.append(ReviewerReport(session: session, missing: "It failed: \(reason)"))
      case .answered(let text):
        do {
          reports.append(ReviewerReport(session: session, answer: try ReviewXML.answer(in: text)))
        } catch {
          reports.append(ReviewerReport(session: session, missing: "Its review could not be read: \(error)"))
        }
      }
    }
    guard reports.contains(where: { $0.answer != nil }) else {
      let reasons = reports.map { "Review \($0.session.number): \($0.missing ?? "")" }.joined(separator: " ")
      return try await fail(review, "No reviewer wrote a readable review. \(reasons)", at: time)
    }
    let judge = review.judge
    try await server.call(.reviewJudge, ReviewJudgeStart(
      owner: review.owner, review: review.review, reports: reports, folder: try await folderPath(review),
      judge: ReviewSessionStart(
        session: ReviewSession(conversation: Self.newID(), role: .judge, number: 0, model: judge.model),
        title: ReviewMessages.judgeTitle(snapshot.title), command: Self.newID(), message: Self.newID(),
        text: try messages.judge(snapshot, reports: reports), thinking: judge.thinking),
      at: time), answer: ReviewStepOutcome.self)
  }

  /// Once the final review is idle, reads its review and decides, or sends
  /// it back an unreadable answer once.
  private func decideWhenJudged(_ review: CodeReviewRecord, at time: Int64) async throws {
    guard let snapshot = review.snapshot, let judge = review.sessions.first(where: { $0.role == .judge }) else {
      return try await fail(review, "The review has no final review session.", at: time)
    }
    switch try await ending(of: judge, review: review) {
    case .working: return
    case .stopped(let title): return try await fail(review, "Stopped by the person in \(title).", at: time)
    case .gone: return try await fail(review, "The final review's session was deleted.", at: time)
    case .failed(let reason): return try await fail(review, "The final review failed: \(reason)", at: time)
    case .answered(let text):
      let answer: ReviewAnswer
      do throws(ReviewXMLError) {
        answer = try ReviewXML.answer(in: text)
      } catch {
        guard review.judgeRetries < Int64(CodeReviewRecord.judgeRetries) else {
          return try await fail(review, "The final review could not be read: \(error)", at: time)
        }
        try await server.call(.reviewJudgeAgain, ReviewJudgeAgain(
          owner: review.owner, review: review.review, command: Self.newID(), message: Self.newID(),
          text: try messages.judgeAgain(error), at: time), answer: ReviewStepOutcome.self)
        return
      }
      try await server.call(.reviewDecide, ReviewDecide(
        owner: review.owner, review: review.review, decision: ReviewDecision(judging: answer, on: snapshot), at: time),
        answer: ReviewStepOutcome.self)
    }
  }

  /// How a session's latest reply ended, if it has.
  private enum SessionEnding {
    case working
    case answered(String)
    case failed(String)
    case stopped(String)
    case gone
  }

  private func ending(of session: ReviewSession, review: CodeReviewRecord) async throws -> SessionEnding {
    try await WorkerReads.read(database) { rows in
      guard let conversation = try await rows.find(
        ConversationRecord.Key(owner: review.owner, conversation: session.conversation))
      else { return .gone }
      guard conversation.runState == .idle else { return .working }
      if let failure = conversation.failure { return .failed(failure) }
      let replies = try await rows.all(MessageRecord.self, where: [
        .equals("owner", review.owner), .equals("conversation", session.conversation),
      ]).filter { $0.role == .assistant }
      guard let last = replies.max(by: { ($0.created, $0.message) < ($1.created, $1.message) }) else {
        return .failed("It ended without an answer.")
      }
      switch last.state {
      case .sent: return .answered(last.text)
      case .cancelled: return .stopped(conversation.title)
      case .failed: return .failed(last.failure ?? "its reply failed")
      case .streaming: return .working
      }
    }
  }

  private func sessionTitles(_ review: CodeReviewRecord) async throws -> [String] {
    try await WorkerReads.read(database) { rows in
      var titles: [String] = []
      for session in review.sessions {
        if let conversation = try await rows.find(
          ConversationRecord.Key(owner: review.owner, conversation: session.conversation))
        {
          titles.append(conversation.title)
        }
      }
      return titles
    }
  }

  private func folderPath(_ review: CodeReviewRecord) async throws -> String {
    let folder = try await WorkerReads.read(database) { rows in
      try await rows.find(WorkFolderRecord.Key(owner: review.owner, folder: review.folder))
    }
    guard let folder else { throw ReviewRefusal("The review's Work folder is gone.") }
    return folder.path
  }

  // MARK: Ending

  private func wait(_ review: CodeReviewRecord, _ reason: String, at time: Int64) async throws {
    guard review.waiting != reason else { return }
    try await server.call(.reviewWait, ReviewWait(owner: review.owner, review: review.review, waiting: reason, at: time),
      answer: ReviewStepOutcome.self)
  }

  func fail(_ review: CodeReviewRecord, _ failure: String, at time: Int64) async throws {
    Self.logger.warning("code review failed", metadata: metadata(review).merging(
      ["failure": "\(failure)"], uniquingKeysWith: { $1 }))
    try await server.call(.reviewFail, ReviewFail(owner: review.owner, review: review.review, failure: failure, at: time),
      answer: ReviewStepOutcome.self)
    if let origin = review.origin {
      await hookReport(review, origin: origin, HookCallbackClient.Result(review: review.review, revision: review.revision, state: "failed", failure: failure))
    }
  }

  private static func newID() -> String { UUID().uuidString.lowercased() }

  func metadata(_ review: CodeReviewRecord) -> Logger.Metadata {
    ["owner": "\(review.owner)", "review": "\(review.review)", "change": "\(review.reference.label)"]
  }
}
