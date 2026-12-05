import Foundation
import HarmonyCore
import KwiftDB
import Logging

/// The app's one connection to its Harmony server: a ``Replica`` kept in sync
/// by a ``SyncTransport``, with typed live queries and mutations on top.
///
/// ``run()`` keeps a session up until its task is cancelled. When a session
/// ends it asks `credentials` for a fresh token and dials again after
/// ``SyncBackoff``'s jittered wait, which starts over after every session the
/// server welcomed; the log says why each session ended and when one is back.
/// Mount it once, for example in the app's
/// `.task`:
///
/// ```swift
/// .task { await connection.run() }
/// ```
///
/// Queries and mutations can be used before, between and after sessions: the
/// replica applies mutations locally at once and keeps them until the server
/// has answered, and a subscription is sent again by every session. Live
/// queries and mutation answers are delivered only while `run()` is running.
public actor HarmonyConnection {
  /// Gives the sign-in token for one session; throws when there is none.
  public typealias Credentials = @Sendable () async throws -> String
  /// An exclusive route for sends, including edits and retries. A refusal or
  /// uncertain reply must never submit a second mutation through the replica.
  public typealias SendRoute = @Sendable (SendMessage) async throws -> SentMessage
  let sendRoute: SendRoute?

  /// Conversation IDs can repeat across owners and servers. Never share a warm tree across connections.
  nonisolated let warmConversations = WarmConversations()
  /// The pick for the next new conversation, shared by every composer here.
  public nonisolated let newChatPlace = NewChatPlace()
  let replica: Replica
  let tracking: ConversationTracking
  private let transport: any SyncTransport
  private let credentials: Credentials
  private let clock: any Clock<Duration>
  /// Time between attempts to restore the account.
  public static let retryDelay: Duration = .seconds(3)
  /// The waits between attempts to reconnect the replica.
  public static let redial = SyncBackoff(first: .seconds(1), longest: .seconds(30))

  private var state = ConnectionState.idle
  private var stateObservers: [UUID: AsyncStream<ConnectionState>.Continuation] = [:]
  var watchers: [Number: AsyncStream<QueryUpdate>.Continuation] = [:]
  private static let logger = Logger(label: "harmony.connection")
  var waiters: [Number: AsyncStream<SyncMutationOutcome>.Continuation] = [:]
  /// Answers that arrived for a mutation still being registered.
  var strayOutcomes: [Number: SyncMutationOutcome] = [:]
  var registrations = 0

  private var isRunning = false
  private var sessionWelcomed = false
  private var sessionReason: String?

  /// Why the replica's storage is unreadable, once a read or write found it
  /// corrupt. ``run()`` returns then; the replica must be discarded
  /// (``Replica/discardHarmony(in:)``) and opened again.
  public private(set) var storageCorruption: String?

  let housekeeping: AsyncStream<Housekeeping>.Continuation
  private let housekeepingInbox: AsyncStream<Housekeeping>

  /// A live query's raw result and whether the server has confirmed it.
  struct QueryUpdate: Sendable {
    var value: Value
    var isSynced: Bool
  }

  /// Chores that ended streams hand back to the connection, which runs them
  /// inside ``run()``.
  enum Housekeeping: Sendable {
    case endWatch(Number)
    case endWait(Number)
    case endStateObserver(UUID)
  }

  /// Which part of ``run()`` ended.
  private enum RunPart: Sendable {
    case housekeeping, upkeep, sessions, corruption
  }

  /// Ends the running ``run()`` once storage is found corrupt.
  private var corruptionSignal: AsyncStream<Void>.Continuation?

  /// Creates a connection.
  ///
  /// - Parameters:
  ///   - replica: The local replica, opened with ``HarmonyFunctions/make()``.
  ///   - transport: Carries the replica to the server.
  ///   - credentials: Called before every session for a fresh token; the app
  ///     passes its Alight Account access token getter.
  ///   - clock: Sleeps between sessions; tests pass a fast or manual clock.
  ///   - sendRoute: Replaces the replica send mutation for this account.
  public init(
    replica: Replica,
    tracking: ConversationTracking,
    transport: any SyncTransport,
    credentials: @escaping Credentials,
    clock: any Clock<Duration> = ContinuousClock(),
    sendRoute: SendRoute? = nil
  ) {
    self.sendRoute = sendRoute
    self.replica = replica
    self.tracking = tracking
    self.transport = transport
    self.credentials = credentials
    self.clock = clock
    (housekeepingInbox, housekeeping) = AsyncStream.makeStream(of: Housekeeping.self, bufferingPolicy: .unbounded)
  }

  /// Closes the replica once ``run()`` has returned, so the account's
  /// replica can be opened again. The connection cannot be used afterwards.
  ///
  /// - Throws: When the replica's storage cannot be closed cleanly.
  public func close() async throws {
    try await replica.close()
  }

  /// Keeps a session up until the calling task is cancelled.
  ///
  /// Call it once at a time; a second call while one is running returns at once.
  public func run() async {
    guard !isRunning else { return }
    isRunning = true
    defer { isRunning = false }
    guard storageCorruption == nil else { return }
    let (corruption, signal) = AsyncStream.makeStream(of: Void.self)
    corruptionSignal = signal
    defer { corruptionSignal = nil }
    await withTaskGroup(of: RunPart.self) { group in
      group.addTask { await self.housekeep(); return .housekeeping }
      group.addTask { await self.keepSessionUp(); return .sessions }
      // The replica's flushes and compactions, beside its operations.
      group.addTask {
        do { try await self.replica.maintain() } catch { await self.note(error) }
        return .upkeep
      }
      group.addTask {
        for await _ in corruption { return .corruption }
        return .housekeeping
      }
      // Sessions run until cancelled; corrupt storage ends them early.
      for await part in group where part == .sessions || part == .corruption { break }
      group.cancelAll()
    }
    setState(.idle)
  }

  /// Follows a chat across view closures and app restarts.
  public func trackConversation(_ id: String) async throws {
    // Bots are subscribed by their task timeline, never by the Chat sidebar.
    guard BotRecord.id(forConversation: id) == nil else { return }
    try await tracking.track(id)
  }

  /// The bounded list of ids to follow, initially the persisted window.
  public func trackedConversations() async -> AsyncStream<[String]> { await tracking.snapshots() }

  /// The connection's state now.
  public var currentState: ConnectionState { state }

  /// The connection's state now and after every change, newest first when the
  /// reader is slow.
  public func states() -> AsyncStream<ConnectionState> {
    let (stream, continuation) = AsyncStream.makeStream(of: ConnectionState.self, bufferingPolicy: .bufferingNewest(1))
    let id = UUID()
    stateObservers[id] = continuation
    continuation.yield(state)
    let housekeeping = housekeeping
    continuation.onTermination = { _ in housekeeping.yield(.endStateObserver(id)) }
    return stream
  }

  // MARK: Sessions

  private func keepSessionUp() async {
    var backoff = Self.redial
    while !Task.isCancelled {
      setState(.connecting(attempt: backoff.attempts + 1))
      sessionWelcomed = false
      sessionReason = nil
      var reason: String?
      do {
        let token = try await credentials()
        await transport.run(credentials: .text(token)) { [self] event in await handle(event) }
        reason = sessionReason
      } catch {
        // People read the reason in the app: its readable description, with
        // the full error in the log.
        Self.logger.notice("session credentials failed", metadata: ["error": "\(error)"])
        reason = (error as? any LocalizedError)?.errorDescription ?? "Sign-in is unavailable."
      }
      if Task.isCancelled { break }
      // A session the server welcomed worked: the next attempt is quick.
      if sessionWelcomed { backoff.reset() }
      let delay = backoff.next()
      Self.logger.notice(
        "session ended; reconnecting",
        metadata: ["reason": "\(reason ?? "closed")", "attempt": "\(backoff.attempts)", "in": "\(delay)"])
      setState(.waiting(attempt: backoff.attempts, delay: delay, reason: reason))
      do { try await clock.sleep(for: delay) } catch {
        Self.logger.debug("reconnect wait stopped", metadata: ["reason": "\(error)"])
        break
      }
    }
  }

  private func handle(_ event: SessionEvent) async {
    switch event {
    case .opened:
      break
    case .closed(let reason):
      sessionReason = sessionReason ?? reason
      // The replica is no longer synced; tell every live query.
      for query in watchers.keys { await publish(query) }
    case .replica(.welcomed):
      if case .connecting(let attempt) = state, attempt > 1 {
        Self.logger.notice("session reconnected", metadata: ["attempt": "\(attempt)"])
      }
      sessionWelcomed = true
      setState(.connected)
    case .replica(.refused(let reason)):
      sessionReason = reason
    case .replica(.changed(let query, _)), .replica(.ready(let query)):
      await publish(query)
    case .replica(.renumbered(let old, let new)):
      if let waiter = waiters.removeValue(forKey: old) { waiters[new] = waiter }
    case .replica(.done(let number, let outcome)):
      if let waiter = waiters.removeValue(forKey: number) {
        waiter.yield(outcome)
        waiter.finish()
      } else if registrations > 0 {
        strayOutcomes[number] = outcome
      }
    }
  }

  private func housekeep() async {
    for await chore in housekeepingInbox {
      switch chore {
      case .endWatch(let query):
        guard watchers.removeValue(forKey: query) != nil else { continue }
        do { try await replica.unsubscribe(query) } catch {
          // Housekeeping has no caller to throw to: the query stays
          // subscribed, and the log says why.
          note(error)
          Self.logger.error("could not end a live query", metadata: ["query": "\(query)", "error": "\(error)"])
        }
        await transport.flush()
      case .endWait(let number):
        waiters.removeValue(forKey: number)
      case .endStateObserver(let id):
        stateObservers.removeValue(forKey: id)
      }
    }
  }

  private func setState(_ new: ConnectionState) {
    guard new != state else { return }
    state = new
    for observer in stateObservers.values { observer.yield(new) }
  }

  /// Notes `error` from the replica; corrupt storage ends ``run()``.
  func note(_ error: any Error) {
    guard storageCorruption == nil, case KwiftDBError.corruptStorage(let reason) = error else { return }
    storageCorruption = reason
    corruptionSignal?.yield()
  }

  /// Ends one registration; with none left, results nobody claimed are dropped.
  func endRegistration() {
    registrations -= 1
    if registrations == 0 { strayOutcomes.removeAll() }
  }

  /// Sends what the replica queued and delivers the events its local calls
  /// produced (a new subscription's first value, a mutation's local effect),
  /// whether or not a session is open.
  func flush() async {
    await transport.flush()
    for event in await replica.takeEvents() { await handle(.replica(event)) }
  }

  /// Gives `query`'s watcher the replica's current value and readiness.
  func publish(_ query: Number) async {
    guard let watcher = watchers[query], let value = await replica.value(of: query) else { return }
    watcher.yield(QueryUpdate(value: value, isSynced: await replica.isReady(query)))
  }
}
