import HarmonyClient
import HarmonyCore
import Testing

struct SendRouteTests {
  @Test(.timeLimit(.minutes(1)))
  func unavailableRouteCannotFallBackToReplica() async throws {
    let request = SendMessage(
      command: "k1", conversation: "c1", newConversation: NewConversation(title: "Hello"),
      message: "m1", parent: nil, text: "Hello", at: ClientHarness.at)
    let harness = try await ClientHarness(sendRoute: { message in
      #expect(message == request)
      throw HarmonyError.signInRequired
    })
    defer { harness.cleanUp() }
    try await harness.running {
      await #expect(throws: HarmonyError.signInRequired) { try await harness.connection.send(request) }
      try await harness.createProject()
      let messages = try await firstValue(of: harness.connection.messages(in: "c1").values) { _ in true }
      #expect(messages.isEmpty)
    }
  }
}
