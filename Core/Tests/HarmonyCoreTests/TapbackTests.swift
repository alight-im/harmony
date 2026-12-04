import HarmonyCore
import KwiftDB
import Testing

/// Emoji on a message's bubbles (docs/DATA.md, Messages).
@Suite("Tapbacks")
struct TapbackTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("one emoji a bubble, replaced and taken off, only on the caller's sent messages", .timeLimit(.minutes(1)))
  func tapbacks() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for (owner, message, state) in [("ada", "m", DeliveryState.sent), ("ada", "live", .streaming), ("bob", "b", .sent)] {
        try await rows.save(MessageRecord(
          owner: owner, conversation: "c", message: message, parent: nil, role: .assistant, text: "One\n\nTwo",
          state: state, created: Self.at, updated: Self.at))
      }
    }
    func tap(_ message: String, _ bubble: Int, _ emoji: String?) async throws -> Bool {
      let number = try await replica.mutate(
        name: HarmonyMutationName.messageTapback.rawValue,
        arguments: try ValueEncoder().encode(
          MessageTapbackSave(conversation: "c", message: message, bubble: bubble, emoji: emoji)))
      guard case .value? = SyncHarness.outcome(number, in: try await harness.sync(replica)) else { return false }
      return true
    }
    #expect(try await tap("m", 1, "👍"))
    #expect(try await tap("m", 0, "❤️"))
    #expect(try await tap("m", 1, "😂"))
    for refused in ["", "a", "1", "👍👍"] { #expect(try await !tap("m", 0, refused)) }
    #expect(try await !tap("live", 0, "👍"))
    #expect(try await !tap("b", 0, "👍"))
    func stored() async throws -> MessageRecord? {
      try await harness.server.change { run in
        try await HarmonyRows(run).find(MessageRecord.Key(owner: "ada", conversation: "c", message: "m"))
      }
    }
    let both = try #require(try await stored())
    #expect(both.tapbacks == [MessageTapback(bubble: 0, emoji: "❤️"), MessageTapback(bubble: 1, emoji: "😂")])
    #expect(both.text == "One\n\nTwo" && both.updated == Self.at)
    #expect(try await tap("m", 0, nil))
    #expect(try await stored()?.tapbacks == [MessageTapback(bubble: 1, emoji: "😂")])
    await harness.close()
  }
}
