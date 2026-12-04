import Foundation
import ReplyStream
import ReplyStreamServer
import Testing

private actor Saved {
  private(set) var calls: [[ReplyEvent]] = []
  func take(_ events: [ReplyEvent]) { calls.append(events) }
}

private struct SaveFailed: Error {}

private struct TemporaryDirectory {
  let url = FileManager.default.temporaryDirectory.appending(path: "reply-tests-\(UUID().uuidString)", directoryHint: .isDirectory)

  func remove() {
    do { try FileManager.default.removeItem(at: url) }
    catch { Issue.record("failed to remove test directory: \(error)") }
  }
}

private func events(of reply: String, owner: String, from: Int = 0, in relay: ReplyRelay) async throws -> [ReplyEvent] {
  var found: [ReplyEvent] = []
  while let event = try await relay.event(from + found.count, of: reply, owner: owner) {
    found.append(event)
    if case .ended = event { break }
  }
  return found
}

@Suite struct ReplyRelayTests {
  @Test func aLateFollowerGetsEverythingThenWhatComesNext() async throws {
    let directory = TemporaryDirectory()
    defer { directory.remove() }
    let relay = try ReplyRelay(directory: directory.url)
    try await relay.begin("r", of: "a")
    try await relay.append([.thinking("hm")], to: "r", of: "a")
    try await relay.append([.text("one ")], to: "r", of: "a")
    async let all = events(of: "r", owner: "a", in: relay)
    async let rest = events(of: "r", owner: "a", from: 1, in: relay)
    try await relay.append([.text("two")], to: "r", of: "a")
    let saved = Saved()
    try await relay.end("r", of: "a") { await saved.take($0) }
    let said: [ReplyEvent] = [.thinking("hm"), .text("one "), .text("two")]
    #expect(try await all == said + [.ended(failure: nil)])
    #expect(try await rest == Array(said.dropFirst()) + [.ended(failure: nil)])
    #expect(await saved.calls == [said])
  }

  @Test func aReplyIsOnlyItsAccounts() async throws {
    let directory = TemporaryDirectory()
    defer { directory.remove() }
    let relay = try ReplyRelay(directory: directory.url)
    try await relay.begin("r", of: "a")
    await #expect(throws: ReplyStreamError.unknownReply) { _ = try await relay.event(0, of: "r", owner: "b") }
    await #expect(throws: ReplyStreamError.unknownReply) { try await relay.append([.text("x")], to: "r", of: "b") }
  }

  @Test func aReplyThatWasNotSavedStaysOpen() async throws {
    let directory = TemporaryDirectory()
    defer { directory.remove() }
    let relay = try ReplyRelay(directory: directory.url)
    try await relay.begin("r", of: "a")
    try await relay.append([.text("kept")], to: "r", of: "a")
    await #expect(throws: SaveFailed.self) { try await relay.end("r", of: "a") { _ in throw SaveFailed() } }
    try await relay.append([.text(" and more")], to: "r", of: "a")
    let saved = Saved()
    try await relay.end("r", of: "a") { await saved.take($0) }
    #expect(await saved.calls == [[.text("kept"), .text(" and more")]])
    await #expect(throws: ReplyStreamError.replyEnded) { try await relay.append([.text("late")], to: "r", of: "a") }
  }

  @Test func aCrashLosesNothingThatWasShown() async throws {
    let directory = TemporaryDirectory()
    defer { directory.remove() }
    let said: [ReplyEvent] = [.text("first "), .parts(Data([1, 2, 3])), .text("second")]
    do {
      let stopped = try ReplyRelay(directory: directory.url)
      try await stopped.begin("r", of: "a")
      try await stopped.append(said, to: "r", of: "a")
    }
    // A record the crash cut short.
    let file = try #require(try FileManager.default.contentsOfDirectory(at: directory.url, includingPropertiesForKeys: nil).first)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data([0, 0, 0, 40, 1, 2]))
    try handle.close()

    let relay = try ReplyRelay(directory: directory.url)
    let saved = Saved()
    try await relay.recover(failure: "the server stopped") { await saved.take($0.events) }
    #expect(await saved.calls == [said])
    #expect(try await events(of: "r", owner: "a", from: 1, in: relay) == Array(said.dropFirst()) + [.ended(failure: "the server stopped")])
    #expect(try FileManager.default.contentsOfDirectory(at: directory.url, includingPropertiesForKeys: nil).isEmpty)
  }

  @Test func anOversizedReplyIsRefused() async throws {
    let directory = TemporaryDirectory()
    defer { directory.remove() }
    let relay = try ReplyRelay(directory: directory.url, byteLimit: 64)
    try await relay.begin("r", of: "a")
    await #expect(throws: ReplyStreamError.tooLarge) {
      try await relay.append([.text(String(repeating: "x", count: 100))], to: "r", of: "a")
    }
  }

  @Test func framesSurviveBeingSplitAnywhere() throws {
    let sent: [ReplyEvent] = [.text("héllo"), .thinking("t"), .parts(Data([9])), .ended(failure: "no")]
    var wire = Data()
    for event in sent {
      wire.append(ReplyFrame.encode(event))
      wire.append(ReplyFrame.heartbeat)
    }
    var buffer = Data()
    var received: [ReplyEvent] = []
    for byte in wire {
      buffer.append(byte)
      received += try ReplyFrame.decode(&buffer)
    }
    #expect(received == sent)
    #expect(buffer.isEmpty)
  }
}
