import Foundation
import HarmonyCore
import KwiftDB
import Logging

/// Answers queued `reply` commands and honours `stop` (docs/DATA.md, Worker).
///
/// Every server instance runs one, as a service: `run()` works until its task
/// is cancelled. The worker wakes on each commit, claims the queued commands
/// that belong to it, runs each reply through the agent harness and writes it
/// into the database as it streams. Every write is a server-only mutation
/// called through `SyncServer.mutate`, so it runs on the replication leader,
/// one at a time, and every replica sees it. Reads come from this instance's
/// own database.
///
/// Every reply runs as a child task of `run()`, so cancelling the worker
/// cancels its replies, and a `stop` command cancels one reply through its
/// stop signal.
public actor ReplyWorker {
  private static let tunnelLogger = Logger(label: "harmony.tunnel")
  private let server: SyncServer
  private let database: Database
  private let harness: AgentHarness
  private let configuration: WorkerConfiguration
  /// Running replies on this instance, by conversation.
  private var running: [ConversationRecord.Key: RunningReply] = [:]

  /// - Parameters:
  ///   - server: Where writes go: each one is a server-only mutation the
  ///     replication leader runs (`ServerFunctions`), so the server must be
  ///     given `ServerFunctions.make()`.
  ///   - database: This instance's own database, which the worker reads. On a
  ///     follower it may trail the leader, so a read only suggests what to do
  ///     and the mutation that follows re-checks.
  public init(server: SyncServer, database: Database, harness: AgentHarness, configuration: WorkerConfiguration) {
    self.server = server
    self.database = database
    self.harness = harness
    self.configuration = configuration
  }

  /// Recovers abandoned commands, then works until the calling task is
  /// cancelled.
  ///
  /// - Throws: When recovery cannot read or write the commands table.
  public func run() async throws {
    do {
      try await recoverAtStart()
    } catch is CancellationError {
      return
    }
    // Commits wake the worker, and so does a timer: a command can become
    // takeable with no commit (its home member never claims it, an instance
    // dies), and an instance that dies commits nothing.
    let (wakes, wake) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    await withDiscardingTaskGroup { group in
      group.addTask {
        for await _ in self.server.commits { wake.yield() }
        wake.finish()
      }
      group.addTask { await self.tick(wake) }
      wake.yield()
      for await _ in wakes {
        for start in await scan() { group.addTask { await self.drive(start, wake: wake) } }
        for command in await takeTitleCommands() { group.addTask { await self.retitle(command) } }
      }
    }
  }

  /// Nothing runs here yet, so every command marked as this instance's was
  /// left by a crash. In a replicated group the leader may not be known yet;
  /// recovery waits for one.
  private func recoverAtStart() async throws {
    while true {
      do {
        try await WorkerRecovery.recover(
          instance: configuration.instance, expiry: configuration.leaseExpiry, now: configuration.now(), on: server
        )
        return
      } catch is ReplicationError {
        try await Task.sleep(for: .milliseconds(100))
      }
    }
  }

  /// Requeues commands whose lease ran out and wakes the worker to look at
  /// the queue again, often enough to notice a command waiting out the
  /// takeover delay.
  private nonisolated func tick(_ wake: AsyncStream<Void>.Continuation) async {
    let interval = min(configuration.renewalInterval, .milliseconds(configuration.takeoverDelay))
    var pruned: Int64 = 0
    while true {
      do { try await Task.sleep(for: interval) } catch { return }
      // Only a command this instance's copy shows as expired is worth a
      // write on the leader; the mutation re-checks.
      let now = configuration.now()
      // Tunnel calls that ended a day ago, once an hour (docs/DATA.md, Tunnel).
      if now - pruned > 3_600_000 {
        pruned = now
        do {
          let unreadable = try await server.call(
            .tunnelCallsPrune, TunnelCallsPrune(before: now - 86_400_000), answer: Int.self)
          if unreadable > 0 {
            Self.tunnelLogger.notice("deleted unreadable tunnel calls", metadata: ["count": "\(unreadable)"])
          }
        } catch {
          Self.tunnelLogger.error("tunnel call prune failed", metadata: ["error": "\(error)"])
        }
        // Login rows nothing can decode poison every typed read of their
        // table; the same hour's round deletes them.
        do {
          let unreadable = try await server.call(.modelLoginsPrune, ModelLoginsPrune(), answer: Int.self)
          if unreadable > 0 {
            Self.tunnelLogger.notice("deleted unreadable model logins", metadata: ["count": "\(unreadable)"])
          }
        } catch {
          Self.tunnelLogger.error("model login prune failed", metadata: ["error": "\(error)"])
        }
        let coldAfterMs = configuration.coldAfterMs()
        if let archiver = configuration.archiver, coldAfterMs > 0 {
          do {
            let archived = try await archiver.archiveIdle(now: now, idleAfterMs: coldAfterMs)
            if archived > 0 {
              configuration.logger.notice("archived idle conversations to cold storage", metadata: ["count": "\(archived)"])
            }
          } catch {
            configuration.logger.error("cold conversation archive pass failed", metadata: ["error": "\(error)"])
          }
        }
      }
      let expiry = configuration.leaseExpiry
      do {
        let abandoned = try await WorkerReads.read(database) { rows in
          try await rows.all(CommandRecord.self, where: [.equals("state", CommandState.running)])
            .contains { now - ($0.lease ?? 0) > expiry }
        }
        if abandoned {
          try await WorkerRecovery.recover(instance: nil, expiry: expiry, now: now, on: server)
        }
      } catch {
        configuration.logger.error("abandoned reply recovery failed", metadata: ["error": "\(error)"])
      }
      wake.yield()
    }
  }

  /// Looks at the queue once, handles stops, and claims the replies this
  /// instance should run.
  func scan() async -> [ReplyStart] {
    let queued: [CommandRecord]
    do {
      queued = try await WorkerReads.read(database) { rows in
        try await rows.all(
          CommandRecord.self,
          where: [.equals("state", CommandState.queued)],
          orderedBy: [Order(column: "created")]
        )
      }
    } catch {
      // Nothing starts while the queue cannot be read; the next pass retries.
      if !Task.isCancelled {
        configuration.logger.error("reply queue unreadable", metadata: ["error": "\(error)"])
      }
      return []
    }
    let members = await configuration.liveMembers()
    let now = configuration.now()
    var claimed: [ReplyStart] = []
    for command in queued {
      switch command.kind {
      case .stop:
        await handleStop(command, now: now)
      case .title:
        // Taken by ``takeTitleCommands()``.
        continue
      case .reply:
        let mine = CommandHome.member(for: command.command, among: members) == configuration.instance
        let waited = now - command.created >= configuration.takeoverDelay
        guard mine || waited, let start = await claim(command) else { continue }
        claimed.append(start)
      }
    }
    return claimed
  }

  /// Takes the queued title commands this instance should run: marks each
  /// completed (so no later scan runs it again) and answers them for
  /// ``retitle(_:)`` to name.
  private func takeTitleCommands() async -> [CommandRecord] {
    let queued: [CommandRecord]
    do {
      queued = try await WorkerReads.read(database) { rows in
        try await rows.all(
          CommandRecord.self,
          where: [.equals("state", CommandState.queued), .equals("kind", CommandKind.title)])
      }
    } catch {
      configuration.logger.error("reading title commands failed", metadata: ["error": "\(error)"])
      return []
    }
    let members = await configuration.liveMembers()
    let now = configuration.now()
    var taken: [CommandRecord] = []
    for command in queued {
      let mine = CommandHome.member(for: command.command, among: members) == configuration.instance
      guard mine || now - command.created >= configuration.takeoverDelay else { continue }
      do {
        try await ReplySteps.completeStop(command, instance: configuration.instance, at: now, on: server)
        taken.append(command)
      } catch {
        configuration.logger.error(
          "title command completion failed", metadata: ["command": "\(command.command)", "error": "\(error)"])
      }
    }
    return taken
  }

  /// Names a conversation again for a title command, with the account's
  /// provider logins.
  private nonisolated func retitle(_ command: CommandRecord) async {
    guard let titler = configuration.titler else { return }
    let key = ConversationRecord.Key(owner: command.owner, conversation: command.conversation)
    let conversation: ConversationRecord?
    do { conversation = try await WorkerReads.read(database) { rows in try await rows.find(key) } } catch {
      configuration.logger.error(
        "reading a conversation to title failed", metadata: ["command": "\(command.command)", "error": "\(error)"])
      return
    }
    guard let conversation else { return }
    let scope = ModelLoginScope(owner: key.owner, conversation: key.conversation)
    await ModelLoginScope.$current.withValue(scope) {
      await titler.nameAgain(conversation)
    }
  }

  /// Claims `command` for this instance and registers its reply as running.
  private func claim(_ command: CommandRecord) async -> ReplyStart? {
    let key = ConversationRecord.Key(owner: command.owner, conversation: command.conversation)
    guard running[key] == nil else { return nil }
    let claimed: ReplyStart?
    do {
      claimed = try await ReplySteps.claim(
        command, reply: UUID().uuidString.lowercased(), instance: configuration.instance,
        at: configuration.now(), on: server
      )
    } catch {
      // The command stays queued; the next scan tries it again.
      configuration.logger.error(
        "reply claim failed", metadata: ["command": "\(command.command)", "error": "\(error)"])
      return nil
    }
    guard let start = claimed else { return nil }
    running[key] = RunningReply(command: command.command)
    return start
  }

  /// Runs one reply until it ends or its stop signal fires. A stop ends
  /// the reply's stream; the run still settles it before this returns.
  private nonisolated func drive(_ start: ReplyStart, wake: AsyncStream<Void>.Continuation) async {
    let key = start.conversationKey
    let stopped = await running[key]?.stopped
    // Both the reply and its optional title use this account's provider logins.
    let scope = ModelLoginScope(owner: key.owner, conversation: key.conversation)
    await ModelLoginScope.$current.withValue(scope) {
      let naming = await ReplyRun(start: start, server: server, database: database, harness: harness, configuration: configuration)
        .run(until: stopped)
      await finished(key, command: start.command.command)
      // A send can arrive between the finish commit and releasing this slot.
      // Scan again now, even when there is no further commit.
      wake.yield()
      if let naming, let titler = configuration.titler, !Task.isCancelled {
        await titler.name(naming)
      }
    }
  }

  private func finished(_ key: ConversationRecord.Key, command: String) {
    guard running[key]?.command == command else { return }
    running.removeValue(forKey: key)?.stop()
  }

  /// A stop is handled by the instance running the conversation's reply, or
  /// by anyone when nothing runs it any more.
  private func handleStop(_ command: CommandRecord, now: Int64) async {
    let key = ConversationRecord.Key(owner: command.owner, conversation: command.conversation)
    let idle: Bool
    do {
      idle = try await WorkerReads.read(database) { rows in
        try await rows.find(key)?.runState != .running
      }
    } catch {
      // The stop stays queued; the next scan handles it.
      configuration.logger.error("stop check failed", metadata: ["command": "\(command.command)", "error": "\(error)"])
      return
    }
    let local = running[key]
    guard local != nil || idle else { return }
    local?.stop()
    do {
      try await ReplySteps.completeStop(command, instance: configuration.instance, at: now, on: server)
    } catch {
      configuration.logger.error("stop completion failed", metadata: ["command": "\(command.command)", "error": "\(error)"])
    }
  }
}

/// A reply running on this instance and the signal that stops it.
struct RunningReply: Sendable {
  let command: String
  let stopped: AsyncStream<Void>
  private let signal: AsyncStream<Void>.Continuation

  init(command: String) {
    self.command = command
    (stopped, signal) = AsyncStream.makeStream(of: Void.self)
  }

  /// Fires the stop signal; the reply's stream ends and the reply settles
  /// as cancelled.
  func stop() {
    signal.finish()
  }
}
