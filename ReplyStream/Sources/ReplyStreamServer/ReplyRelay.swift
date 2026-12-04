import Foundation
import Logging
import ReplyStream

/// The replies a server is writing. The worker appends to them; devices read
/// them from any event onwards, live. Saving the finished message is the
/// worker's, once, through ``end(_:of:failure:save:)``.
///
/// With a ``ReplyGroup`` the relay also keeps the other servers' copies, and a
/// server that takes over ends their replies with ``recover(failure:save:)``.
public actor ReplyRelay: ReplyMember {
  /// A reply a process stopped before ending.
  public struct Interrupted: Sendable {
    public var owner: String
    public var reply: String
    public var events: [ReplyEvent]
  }

  private struct Key: Hashable {
    var owner: String
    var reply: String
  }

  private struct Reply {
    var events: [ReplyEvent] = []
    /// How many of `events` followers may see.
    var shown = 0
    var bytes = 0
    var journal: ReplyJournal?
    var ended = false
    /// Set while events are on their way to the group, or the finished reply
    /// is being saved: nothing more is taken.
    var writing = false
    /// Followers waiting for the next event.
    var waiting: [UUID: CheckedContinuation<Void, Never>] = [:]
  }

  /// Another server's reply.
  private struct Copy {
    var events: [ReplyEvent] = []
    var journal: ReplyJournal
  }

  private let directory: URL
  private let group: ReplyGroup
  private let byteLimit: Int
  /// How long an ended reply stays for a follower that is behind. Later ones
  /// read the saved message.
  private let retention: Duration
  private let logger: Logger
  private var replies: [Key: Reply] = [:]
  private var copies: [Key: Copy] = [:]
  /// The latest leadership term another server has shown.
  private var latestTerm: UInt64 = 0

  public init(directory: URL, group: ReplyGroup = .alone, byteLimit: Int = 16 << 20, retention: Duration = .seconds(60),
              logger: Logger = Logger(label: "harmony.reply-stream")) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    self.directory = directory
    self.group = group
    self.byteLimit = byteLimit
    self.retention = retention
    self.logger = logger
  }

  // MARK: Writing

  public func begin(_ reply: String, of owner: String) throws {
    let key = Key(owner: owner, reply: reply)
    guard replies[key] == nil else { throw ReplyStreamError.replyExists }
    replies[key] = Reply(journal: try ReplyJournal.create(in: directory, owner: owner, reply: reply))
  }

  /// Keeps `events` on this disk and on a majority of the group, then shows
  /// them to the followers. Give what arrived together in one call: each call
  /// is one synced write on every member.
  ///
  /// - Throws: ``ReplyStreamError/noMajority`` when too few members kept them.
  ///   They stay on this disk, unshown, and go with the next call.
  public func append(_ events: [ReplyEvent], to reply: String, of owner: String) async throws {
    let key = Key(owner: owner, reply: reply)
    guard var state = replies[key] else { throw ReplyStreamError.unknownReply }
    guard !state.ended, let journal = state.journal else { throw ReplyStreamError.replyEnded }
    guard !state.writing else { throw ReplyStreamError.replyBusy }
    for event in events {
      if case .ended = event { throw ReplyStreamError.malformed("a reply ends through `end`") }
      state.bytes += ReplyFrame.encode(event).count
    }
    guard state.bytes <= byteLimit else { throw ReplyStreamError.tooLarge }
    try journal.append(events)
    state.events += events
    state.writing = true
    replies[key] = state
    let (all, from) = (state.events, state.shown)
    do { try await mirror(key, all, from: from) } catch {
      replies[key]?.writing = false
      throw error
    }
    guard var mirrored = replies[key] else { throw ReplyStreamError.unknownReply }
    mirrored.writing = false
    mirrored.shown = all.count
    wake(&mirrored)
    replies[key] = mirrored
  }

  /// Ends a reply: `save` gets everything it held and must make it durable;
  /// only then are the followers told and the journals removed. When `save`
  /// throws the reply stays open, to be ended again.
  public func end(_ reply: String, of owner: String, failure: String? = nil,
                  save: @Sendable ([ReplyEvent]) async throws -> Void) async throws {
    let key = Key(owner: owner, reply: reply)
    guard let state = replies[key] else { throw ReplyStreamError.unknownReply }
    guard !state.ended else { throw ReplyStreamError.replyEnded }
    guard !state.writing else { throw ReplyStreamError.replyBusy }
    replies[key]?.writing = true
    do { try await save(state.events) } catch {
      replies[key]?.writing = false
      throw error
    }
    guard var saved = replies[key] else { throw ReplyStreamError.unknownReply }
    saved.events.append(.ended(failure: failure))
    saved.shown = saved.events.count
    saved.ended = true
    saved.writing = false
    try saved.journal?.remove()
    saved.journal = nil
    wake(&saved)
    replies[key] = saved
    expire(key)
    await dropCopies(of: key)
  }

  private func mirror(_ key: Key, _ events: [ReplyEvent], from: Int) async throws {
    let needed = group.needed
    guard needed > 0 else { return }
    let term = await group.term()
    let (answers, sink) = AsyncStream.makeStream(of: Bool.self)
    for member in group.others {
      // Not a task group: a member that does not answer must not hold up a
      // reply the majority already has.
      Task {
        do {
          var start = from
          while true {
            let frames = events[start...].reduce(into: Data()) { $0.append(ReplyFrame.encode($1)) }
            let held = try await member.keep(
              ReplyCopy(term: term, owner: key.owner, reply: key.reply, from: start, frames: frames))
            if held >= events.count { break }
            guard held >= 0, held < start else { throw ReplyStreamError.malformed("a member holds \(held) events") }
            start = held
          }
          sink.yield(true)
        } catch {
          logger.warning("a member did not keep a reply", metadata: ["reply": "\(key.reply)", "error": "\(error)"])
          sink.yield(false)
        }
      }
    }
    var kept = 0
    var failed = 0
    for await answer in answers {
      if answer { kept += 1 } else { failed += 1 }
      if kept >= needed { return }
      if failed > group.others.count - needed { throw ReplyStreamError.noMajority }
    }
    try Task.checkCancellation()
    throw ReplyStreamError.noMajority
  }

  /// Tells the others a saved reply is done with. One that misses this keeps
  /// its copy, which a takeover then saves again: saving must allow that.
  private func dropCopies(of key: Key) async {
    let term = await group.term()
    for member in group.others {
      Task {
        do { try await member.drop(key.reply, of: key.owner, term: term) } catch {
          logger.warning("a member kept a saved reply", metadata: ["reply": "\(key.reply)", "error": "\(error)"])
        }
      }
    }
  }

  // MARK: Copies of another server's replies

  private func admit(_ term: UInt64) async throws {
    let own = await group.term()
    guard term >= latestTerm, term >= own else { throw ReplyStreamError.staleLeader }
    latestTerm = term
  }

  public func keep(_ copy: ReplyCopy) async throws -> Int {
    try await admit(copy.term)
    var frames = copy.frames
    let events = try ReplyFrame.decode(&frames)
    guard frames.isEmpty, copy.from >= 0 else { throw ReplyStreamError.malformed("a partial copy") }
    let key = Key(owner: copy.owner, reply: copy.reply)
    var held: Copy
    if let existing = copies[key] {
      held = existing
    } else if copy.from == 0 {
      held = Copy(journal: try ReplyJournal.create(in: directory, owner: copy.owner, reply: copy.reply))
    } else {
      return 0
    }
    let count = held.events.count
    guard copy.from <= count else { return count }
    let new = Array(events.dropFirst(count - copy.from))
    guard held.events.reduce(0, { $0 + ReplyFrame.encode($1).count }) + copy.frames.count <= byteLimit else {
      throw ReplyStreamError.tooLarge
    }
    if !new.isEmpty { try held.journal.append(new) }
    held.events += new
    copies[key] = held
    return held.events.count
  }

  public func held(term: UInt64) async throws -> [HeldReply] {
    try await admit(term)
    return try journals().map { found in
      HeldReply(owner: found.key.owner, reply: found.key.reply,
                frames: found.events.reduce(into: Data()) { $0.append(ReplyFrame.encode($1)) })
    }
  }

  public func drop(_ reply: String, of owner: String, term: UInt64) async throws {
    try await admit(term)
    try discard(Key(owner: owner, reply: reply))
  }

  // MARK: Taking over

  /// Ends and saves every unfinished reply: those a stopped process left on
  /// this disk and, in a group, those the previous leader was writing, so a
  /// device that reconnects reads all it was shown. `save` makes one durable,
  /// and must leave an already saved reply alone; a reply it throws for stays
  /// on disk for the next call.
  ///
  /// Call it on a server that runs alone when it starts, and in a group each
  /// time this server becomes the leader, before it writes.
  public func recover(failure: String, save: @Sendable (Interrupted) async throws -> Void) async throws {
    var found: [Key: [ReplyEvent]] = [:]
    for journal in try journals() where journal.events.count >= (found[journal.key]?.count ?? 0) {
      found[journal.key] = journal.events
    }
    let needed = group.needed
    if needed > 0 {
      let term = await group.term()
      var answered = 0
      // Any majority that answers includes a member holding each event shown.
      await withTaskGroup(of: [HeldReply]?.self) { tasks in
        for member in group.others {
          tasks.addTask {
            do { return try await member.held(term: term) } catch {
              self.logger.warning("a member did not say which replies it holds", metadata: ["error": "\(error)"])
              return nil
            }
          }
        }
        for await answer in tasks {
          guard let answer else { continue }
          answered += 1
          for held in answer {
            var frames = held.frames
            let key = Key(owner: held.owner, reply: held.reply)
            do {
              let events = try ReplyFrame.decode(&frames)
              if events.count >= (found[key]?.count ?? 0) { found[key] = events }
            } catch {
              logger.error("a member's copy of a reply is damaged", metadata: ["reply": "\(held.reply)", "error": "\(error)"])
            }
          }
        }
      }
      guard answered >= needed else { throw ReplyStreamError.noMajority }
    }
    for (key, events) in found {
      let ending = events + [.ended(failure: failure)]
      do {
        try await save(Interrupted(owner: key.owner, reply: key.reply, events: events))
      } catch {
        logger.error("an interrupted reply was not saved; its journal stays", metadata: ["reply": "\(key.reply)", "error": "\(error)"])
        continue
      }
      var reply = Reply(events: ending, shown: ending.count, ended: true)
      reply.waiting = replies[key]?.waiting ?? [:]
      wake(&reply)
      replies[key] = reply
      try discard(key)
      expire(key)
      await dropCopies(of: key)
    }
  }

  private func journals() throws -> [(key: Key, file: URL, events: [ReplyEvent])] {
    var found: [(key: Key, file: URL, events: [ReplyEvent])] = []
    for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    where file.pathExtension == "reply" {
      guard let journal = try ReplyJournal.read(file) else {
        try FileManager.default.removeItem(at: file)
        continue
      }
      found.append((Key(owner: journal.owner, reply: journal.reply), file, journal.events))
    }
    return found
  }

  /// Removes every journal of one reply.
  private func discard(_ key: Key) throws {
    copies.removeValue(forKey: key)
    for journal in try journals() where journal.key == key {
      try FileManager.default.removeItem(at: journal.file)
    }
  }

  // MARK: Following

  /// Event number `index` of a reply, waiting for it to happen. Nil past the
  /// end of an ended reply.
  public func event(_ index: Int, of reply: String, owner: String) async throws -> ReplyEvent? {
    let key = Key(owner: owner, reply: reply)
    while true {
      try Task.checkCancellation()
      guard let state = replies[key] else { throw ReplyStreamError.unknownReply }
      if index < state.shown { return state.events[index] }
      if state.ended { return nil }
      let waiter = UUID()
      await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
          if Task.isCancelled { continuation.resume() } else { replies[key]?.waiting[waiter] = continuation }
        }
      } onCancel: {
        Task { await self.abandon(waiter, of: reply, owner: owner) }
      }
    }
  }

  /// Whether `owner` has a reply of that name here.
  public func holds(_ reply: String, of owner: String) -> Bool { replies[Key(owner: owner, reply: reply)] != nil }

  private func abandon(_ waiter: UUID, of reply: String, owner: String) {
    replies[Key(owner: owner, reply: reply)]?.waiting.removeValue(forKey: waiter)?.resume()
  }

  private func wake(_ state: inout Reply) {
    for continuation in state.waiting.values { continuation.resume() }
    state.waiting.removeAll()
  }

  private func expire(_ key: Key) {
    let retention = retention
    Task {
      do { try await Task.sleep(for: retention) } catch {
        logger.debug("reply retention was cut short", metadata: ["error": "\(error)"])
      }
      forget(key)
    }
  }

  private func forget(_ key: Key) {
    guard replies[key]?.ended == true else { return }
    replies.removeValue(forKey: key)
  }
}
