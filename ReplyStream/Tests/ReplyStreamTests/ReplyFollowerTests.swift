import Foundation
import Hummingbird
import HummingbirdTesting
import ReplyStream
import ReplyStreamServer
import Testing

private actor Received {
  private(set) var events: [ReplyEvent] = []
  func take(_ event: ReplyEvent) { events.append(event) }
}

private struct SignInRefused: Error {}

@Suite struct ReplyFollowerTests {
  private func withServer(_ body: @Sendable (ReplyRelay, URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "reply-http-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) }
      catch { Issue.record("failed to remove test directory: \(error)") }
    }
    let relay = try ReplyRelay(directory: directory)
    let router = Router()
    ReplyRoutes(relay: relay, heartbeat: .milliseconds(50)) { token in
      guard token == "token-a" else { throw HTTPError(.unauthorized) }
      return "a"
    }.add(to: router)
    try await Application(router: router).test(.live) { client in
      let port = try #require(client.port)
      try await body(relay, try #require(URL(string: "http://localhost:\(port)")))
    }
  }

  @Test func aDeviceJoiningMidReplyGetsAllOfItOverASocket() async throws {
    try await withServer { relay, base in
      try await relay.begin("r", of: "a")
      try await relay.append([.text("before ")], to: "r", of: "a")
      let received = Received()
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          try await ReplyFollower(base: base, token: { "token-a" }).follow("r") { await received.take($0) }
        }
        while await received.events.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try await relay.append([.text("after")], to: "r", of: "a")
        try await relay.end("r", of: "a") { _ in }
        try await group.waitForAll()
      }
      #expect(await received.events == [.text("before "), .text("after"), .ended(failure: nil)])
    }
  }

  @Test func anUnknownReplyAndAWrongTokenAreNotRetried() async throws {
    try await withServer { relay, base in
      try await relay.begin("r", of: "a")
      await #expect(throws: ReplyStreamError.unknownReply) {
        try await ReplyFollower(base: base, token: { "token-a" }).follow("other") { _ in }
      }
      await #expect(throws: ReplyStreamError.refused(status: 401)) {
        try await ReplyFollower(base: base, token: { "wrong" }).follow("r") { _ in }
      }
    }
  }
}
