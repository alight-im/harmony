import Foundation
import Hummingbird
import HummingbirdTesting
import ReplyStream
import ReplyStreamServer
import Testing

private actor Saved {
  private(set) var replies: [ReplyRelay.Interrupted] = []
  func take(_ reply: ReplyRelay.Interrupted) { replies.append(reply) }
}

private actor Term {
  private(set) var value: UInt64 = 1
  func advance() { value += 1 }
}

/// A member that can be cut off.
private actor Link: ReplyMember {
  private let relay: ReplyRelay
  private var down = false
  init(_ relay: ReplyRelay) { self.relay = relay }
  func cut() { down = true }
  func restore() { down = false }
  private func reach() throws -> ReplyRelay {
    if down { throw ReplyStreamError.refused(status: 503) }
    return relay
  }
  func keep(_ copy: ReplyCopy) async throws -> Int { try await reach().keep(copy) }
  func held(term: UInt64) async throws -> [HeldReply] { try await reach().held(term: term) }
  func drop(_ reply: String, of owner: String, term: UInt64) async throws { try await reach().drop(reply, of: owner, term: term) }
}

private struct Directories {
  let root = FileManager.default.temporaryDirectory.appending(path: "reply-group-\(UUID().uuidString)", directoryHint: .isDirectory)

  func callAsFunction(_ name: String) -> URL { root.appending(path: name, directoryHint: .isDirectory) }

  func remove() {
    do { try FileManager.default.removeItem(at: root) }
    catch { Issue.record("failed to remove test directory: \(error)") }
  }
}

@Suite struct ReplyTakeoverTests {
  @Test func aTakeoverKeepsEverythingThatWasShownWithAMemberDown() async throws {
    let directory = Directories()
    defer { directory.remove() }
    let term = Term()
    let second = try ReplyRelay(directory: directory("b"), group: .alone)
    let third = try ReplyRelay(directory: directory("c"), group: .alone)
    let toSecond = Link(second)
    let toThird = Link(third)
    let leader = try ReplyRelay(
      directory: directory("a"), group: ReplyGroup(others: [toSecond, toThird], term: { 1 }))
    try await leader.begin("r", of: "o")
    await toThird.cut()
    try await leader.append([.text("one ")], to: "r", of: "o")
    await toSecond.cut()
    await toThird.restore()
    // The third missed the first event and is sent it again.
    try await leader.append([.text("two")], to: "r", of: "o")

    // The second becomes leader, hearing only from the third.
    await term.advance()
    let unreachable = Link(leader)
    await unreachable.cut()
    let next = try ReplyRelay(
      directory: directory("b"), group: ReplyGroup(others: [unreachable, third], term: { await term.value }))
    let saved = Saved()
    try await next.recover(failure: "the server stopped") { await saved.take($0) }
    #expect(await saved.replies.map(\.events) == [[.text("one "), .text("two")]])
    #expect(try await next.event(2, of: "r", owner: "o") == .ended(failure: "the server stopped"))

    // The replaced leader can show nothing more: the third refuses its term and
    // the second is the new leader.
    await #expect(throws: ReplyStreamError.noMajority) { try await leader.append([.text(" late")], to: "r", of: "o") }
  }

  @Test func nothingIsShownWithoutAMajority() async throws {
    let directory = Directories()
    defer { directory.remove() }
    let other = try ReplyRelay(directory: directory("b"))
    let third = try ReplyRelay(directory: directory("c"))
    let links = [Link(other), Link(third)]
    let leader = try ReplyRelay(directory: directory("a"), group: ReplyGroup(others: links, term: { 1 }))
    try await leader.begin("r", of: "o")
    for link in links { await link.cut() }
    await #expect(throws: ReplyStreamError.noMajority) { try await leader.append([.text("held back")], to: "r", of: "o") }
    let waiting = Task { try await leader.event(0, of: "r", owner: "o") }
    for link in links { await link.restore() }
    try await leader.append([.text("now")], to: "r", of: "o")
    #expect(try await waiting.value == .text("held back"))
    #expect(try await leader.event(1, of: "r", owner: "o") == .text("now"))
    // A majority was enough to show them; the last member still writes its
    // copy, which must end before its directory is removed.
    let everything = ReplyFrame.encode(.text("held back")) + ReplyFrame.encode(.text("now"))
    let deadline = ContinuousClock.now + .seconds(60)
    for member in [other, third] {
      while try await member.held(term: 1).map(\.frames) != [everything], ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(5))
      }
      #expect(try await member.held(term: 1).map(\.frames) == [everything])
    }
  }

  @Test func aTakeoverWithoutAMajorityIsRefused() async throws {
    let directory = Directories()
    defer { directory.remove() }
    let links = [Link(try ReplyRelay(directory: directory("b"))), Link(try ReplyRelay(directory: directory("c")))]
    for link in links { await link.cut() }
    let next = try ReplyRelay(directory: directory("a"), group: ReplyGroup(others: links, term: { 2 }))
    await #expect(throws: ReplyStreamError.noMajority) { try await next.recover(failure: "stopped") { _ in } }
  }

  @Test func membersAreReachedOverHTTPWithTheGroupsSecretOnly() async throws {
    let directory = Directories()
    defer { directory.remove() }
    let member = try ReplyRelay(directory: directory("b"))
    let router = Router()
    ReplyMemberRoutes(relay: member, secret: "group secret").add(to: router)
    try await Application(router: router).test(.live) { client in
      let port = try #require(client.port)
      let base = try #require(URL(string: "http://localhost:\(port)"))
      let remote = RemoteReplyMember(base: base, secret: "group secret")
      let frames = ReplyFrame.encode(.text("hi"))
      #expect(try await remote.keep(ReplyCopy(term: 2, owner: "o", reply: "r", from: 0, frames: frames)) == 1)
      #expect(try await remote.held(term: 2) == [HeldReply(owner: "o", reply: "r", frames: frames)])
      await #expect(throws: ReplyStreamError.staleLeader) { _ = try await remote.held(term: 1) }
      await #expect(throws: ReplyStreamError.refused(status: 401)) {
        _ = try await RemoteReplyMember(base: base, secret: "wrong").held(term: 2)
      }
      try await remote.drop("r", of: "o", term: 2)
      #expect(try await remote.held(term: 2).isEmpty)
    }
  }
}
