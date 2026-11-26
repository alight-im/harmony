import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// A streaming reply written by the server reaches a subscribed replica chunk
/// by chunk through the messages query.
@Suite("Streaming replies")
struct StreamingTests {
  @Test("the messages query shows a streaming reply's text so far", .timeLimit(.minutes(1)))
  func streamingReply() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await SendTests.createProject(replica, harness)
    _ = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(command: "k1", conversation: "c1", newConversation: NewConversation(project: "p1", title: "Hello"),
                  message: "m1", parent: nil, text: "hi", at: SendTests.at)
    ))
    try await harness.sync(replica)
    let (query, _) = try await harness.subscribe(replica, .messages, try ValueEncoder().encode(MessagesQuery(conversation: "c1")))

    // What the worker does: start the reply, then append to its stream.
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      let streams = await rows.streams()
      let text = try await streams.begin(id: "harmony:ada:a1:text")
      try await rows.save(
        MessageRecord(owner: "ada", conversation: "c1", message: "a1", parent: "m1", role: .assistant, text: "",
                      state: .streaming, textStream: text, created: SendTests.at + 1, updated: SendTests.at + 1))
    }
    for (sequence, chunk) in ["Hel", "lo!"].enumerated() {
      try await harness.server.change { run in
        try await HarmonyRows(run).streams().append("harmony:ada:a1:text", sequence: Number(Int64(sequence)), content: chunk)
      }
    }
    let events = try await harness.sync(replica)
    let messages = try ValueDecoder().decode([MessageRecord].self, from: try #require(SyncHarness.latest(query, in: events)))
    #expect(messages.map(\.text) == ["hi", "Hello!"])
    #expect(messages.last?.state == .streaming)
    await harness.close()
  }
}
