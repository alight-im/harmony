import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

@Suite("Connection")
struct ConnectionTests {
  @Test("backoff doubles up to the cap and jitter trims up to half")
  func backoffDelays() {
    let policy = BackoffPolicy(initial: .seconds(1), maximum: .seconds(10), multiplier: 2)
    #expect((1...6).map { policy.delay(afterAttempt: $0, jitter: 1) } == [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(10), .seconds(10)])
    #expect(policy.delay(afterAttempt: 3, jitter: 0) == .seconds(2))
    #expect(policy.delay(afterAttempt: 1000, jitter: 1) == .seconds(10))
  }

  @Test("refused sessions are retried with growing waits and fresh credentials", .timeLimit(.minutes(1)))
  func retriesWithBackoff() async throws {
    let clock = RecordingClock()
    // The first three tokens are empty, which the server refuses.
    let harness = try await ClientHarness(token: { $0 <= 3 ? "" : "ada" }, clock: clock)
    defer { harness.cleanUp() }
    try await harness.running {
      _ = try await firstValue(of: await harness.connection.states()) { $0 == .connected }
    }
    #expect(await clock.log.delays == [.seconds(1), .seconds(2), .seconds(4)])
    #expect(await harness.tokens.requests == 4)
  }

  @Test("a lost session is reopened with a fresh token and queries keep working", .timeLimit(.minutes(1)))
  func reconnects() async throws {
    let harness = try await ClientHarness(clock: RecordingClock())
    defer { harness.cleanUp() }
    try await harness.running {
      let states = await harness.connection.states()
      _ = try await firstValue(of: states) { $0 == .connected }
      await harness.transport.drop()
      _ = try await firstValue(of: states) { if case .waiting = $0 { true } else { false } }
      _ = try await firstValue(of: states) { $0 == .connected }
      try await harness.createProject()
      let projects = try await firstValue(of: harness.connection.projects().values) { !$0.isEmpty }
      #expect(projects.map(\.title) == ["Personal"])
    }
    let requests = await harness.tokens.requests
    #expect(requests == 2, "requests: \(requests)")
  }

  @Test("a token that cannot be fetched is retried", .timeLimit(.minutes(1)))
  func credentialFailure() async throws {
    let harness = try await ClientHarness(token: { try $0 == 1 ? { throw TokenError() }() : "ada" }, clock: RecordingClock())
    defer { harness.cleanUp() }
    try await harness.running {
      let states = await harness.connection.states()
      let waiting = try await firstValue(of: states) { if case .waiting = $0 { true } else { false } }
      guard case .waiting(_, _, let reason?) = waiting else { Issue.record("no reason"); return }
      #expect(reason.hasPrefix("no credentials"))
      _ = try await firstValue(of: states) { $0 == .connected }
    }
  }

  struct TokenError: Error {}
}
