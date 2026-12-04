import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

/// `harmony-search` over the message index (docs/DATA.md, Search).
@Suite("Message search")
struct MessageSearchTests {
  @Test("finds messages by every word, a word's start and a quoted phrase, and forgets deleted ones",
        .timeLimit(.minutes(1)))
  func search() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.running {
      try await harness.createProject()
      let connection = harness.connection
      _ = try await connection.send(
        SendMessage(
          command: "k1", conversation: "c1", newConversation: NewConversation(project: "p1", title: "Trip"),
          message: "m1", parent: nil, text: "Où dormir à Kyōto en décembre ?", at: ClientHarness.at))
      try await harness.finishReply(
        message: "m2", parent: "m1", text: "Stay near Gion for the old streets of Kyoto. Anthropic.", at: ClientHarness.at + 1)

      // Every word, in any case and without accents.
      let both = try await firstValue(of: connection.search("kyoto decembre").values) { !$0.hits.isEmpty }
      #expect(both.hits.map(\.message) == ["m1"])
      #expect(both.hits.first?.title == "Trip")

      // The last word may be the start of one; newest first.
      let started = try await firstValue(of: connection.search("kyo").values) { $0.hits.count == 2 }
      #expect(started.hits.map(\.message) == ["m2", "m1"])

      for text in ["Anthropic", "anthrop", "\"Anthropic\""] {
        let matches = try await firstValue(of: connection.search(text).values) { !$0.hits.isEmpty }
        #expect(matches.hits.map(\.message) == ["m2"])
      }

      // Quoted text must appear as written.
      let phrase = try await firstValue(of: connection.search("\"old streets\"").values) { !$0.hits.isEmpty }
      #expect(phrase.hits.map(\.message) == ["m2"])
      #expect(phrase.hits.first?.snippet.contains("old streets") == true)
      let wrongOrder = try await firstValue(of: connection.search("\"streets old\"").values) { _ in true }
      #expect(wrongOrder.hits.isEmpty)

      // A deleted conversation's messages leave the index with it.
      try await connection.deleteConversation(ConversationTarget(conversation: "c1", at: ClientHarness.at + 2))
      let gone = try await firstValue(of: connection.search("kyoto").values) { $0.hits.isEmpty }
      #expect(gone.hits.isEmpty)
    }
  }
}
