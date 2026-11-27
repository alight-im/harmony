import HarmonyCore
import Testing

/// A streaming reply's blocks are completed with what streamed since they
/// were written (docs/DATA.md, Message blocks).
@Suite("Message streamed blocks")
struct MessageStreamedBlocksTests {
  @Test("text after the last written block extends it or follows it")
  func tails() {
    let written = [
      MessageBlock(kind: .reasoning, text: "Plan"),
      MessageBlock(kind: .text, text: "Let me"),
      MessageBlock(kind: .call, call: "c1"),
    ]
    let completed = MessageRecord.blocks(
      written, streamedText: "Let me check.Done", streamedThinking: "PlanMore")
    #expect(completed.map(\.kind) == [.reasoning, .text, .call, .reasoning, .text])
    #expect(completed.map(\.text) == ["Plan", "Let me", nil, "More", " check.Done"])

    let open = MessageRecord.blocks(
      [MessageBlock(kind: .text, text: "Hé")], streamedText: "Héllo", streamedThinking: "")
    #expect(open == [MessageBlock(kind: .text, text: "Héllo")])
  }
}
