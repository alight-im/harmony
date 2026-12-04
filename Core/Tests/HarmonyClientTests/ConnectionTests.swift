import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

@Suite("Connection")
struct ConnectionTests {
  @Test("refused sessions are retried after growing, jittered waits and with fresh credentials", .timeLimit(.minutes(1)))
  func retriesWithBackoff() async throws {
    let clock = RecordingClock()
    // The first three tokens are empty, which the server refuses.
    let harness = try await ClientHarness(token: { $0 <= 3 ? "" : "ada" }, clock: clock)
    defer { harness.cleanUp() }
    try await harness.running {
      _ = try await firstValue(of: await harness.connection.states()) { $0 == .connected }
    }
    let delays = await clock.log.delays
    #expect(delays.count == 3)
    // Each wait is within its attempt's ceiling, and the ceilings grow.
    var backoff = HarmonyConnection.redial
    for delay in delays {
      let ceiling = backoff.ceiling
      #expect(delay >= ceiling / 2 && delay <= ceiling, "wait \(delay) outside \(ceiling / 2)...\(ceiling)")
      _ = backoff.next()
    }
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
      // What a person reads: never the bare error, which is in the log.
      #expect(reason == "Sign-in is unavailable.")
      _ = try await firstValue(of: states) { $0 == .connected }
    }
  }

  struct TokenError: Error {}
}
