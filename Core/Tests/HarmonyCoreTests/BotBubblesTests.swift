import HarmonyCore
import Testing

/// How the Chat Bot's reply becomes the bubbles its thread shows.
@Suite("Bot bubbles")
struct BotBubblesTests {
  @Test("only the marker starts a bubble, and a bubble is one running text", arguments: [
    ("It is out!\n\n[Devin](https://a.b)", ["It is out! [Devin](https://a.b)"]),
    ("One.\n\nStill one.\n[next]\nTwo.", ["One. Still one.", "Two."]),
    ("One.\n \n\n\nStill one.\n", ["One. Still one."]),
    ("One.\r\n\r\nStill one.", ["One. Still one."]),
    ("One.\n[next]\n[quiet]", ["One."]),
    ("[quiet]", []),
  ])
  func bubbles(reply: String, expected: [String]) {
    #expect(BotMutations.bubbles(of: reply) == expected)
  }

  @Test("a list the person asked for keeps its lines")
  func list() {
    #expect(BotMutations.bubbles(of: "Take:\n- milk\n- eggs") == ["Take:\n- milk\n- eggs"])
  }
}
