import HarmonyClient
import Testing

@Suite("Text pacing")
struct TextPacerTests {
  /// Releases every step from `from` to `to`, answering what shows then.
  private func run(_ pacer: inout TextPacer, from: Int, to: Int) -> String {
    for time in stride(from: from, through: to, by: 60) { pacer.release(at: .milliseconds(time)) }
    return pacer.shown
  }

  @Test("text waits for its sentence and comes in one piece at a time")
  func wholeSentences() {
    var pacer = TextPacer()
    pacer.take("The first sentence is here. The second one is", ended: false, at: .zero)
    #expect(run(&pacer, from: 0, to: 600) == "The first sentence is here. ")
    pacer.take("The first sentence is here. The second one is whole too. And a", ended: false, at: .milliseconds(620))
    #expect(run(&pacer, from: 660, to: 660) == "The first sentence is here. The second one is whole too. ")
  }

  @Test("the next piece waits until the one before has mostly come in")
  func onePieceAtATime() {
    var pacer = TextPacer()
    let first = "The first sentence is here. "
    pacer.take(first + "The second one is whole too. ", ended: false, at: .zero)
    pacer.release(at: .zero)
    #expect(pacer.shown == first)
    #expect(pacer.needsAnother)
    pacer.release(at: .milliseconds(120))
    #expect(pacer.shown == first)
    pacer.release(at: TextPacer.gap)
    #expect(!pacer.isWaiting)
  }

  @Test("a sentence that takes long shows the words it has")
  func patience() {
    var pacer = TextPacer()
    pacer.take("A slow sentence that has not yet come to its e", ended: false, at: .zero)
    #expect(run(&pacer, from: 0, to: 1_440).isEmpty)
    #expect(pacer.needsAnother)
    #expect(run(&pacer, from: 1_500, to: 1_500) == "A slow sentence that has not yet come to its ")
  }

  @Test("a short line ends its piece only with its paragraph")
  func shortLines() {
    var pacer = TextPacer()
    pacer.take("Sure!", ended: false, at: .zero)
    #expect(run(&pacer, from: 0, to: 300).isEmpty)
    pacer.take("Sure!\n\nHere", ended: false, at: .milliseconds(310))
    #expect(run(&pacer, from: 360, to: 360) == "Sure!\n\n")
  }

  @Test("a sentence that ends inside a mark waits for the mark to close")
  func sentenceInsideAMark() {
    var pacer = TextPacer()
    let text = "**A bold sentence ends here. And goes on** until its real end. "
    pacer.take(text, ended: false, at: .zero)
    #expect(run(&pacer, from: 0, to: 0) == text)
  }

  @Test("a large lump shows within about three seconds")
  func keepsUp() {
    var pacer = TextPacer()
    let text = String(repeating: "A sentence of some words. ", count: 60)
    pacer.take(text, ended: false, at: .zero)
    #expect(run(&pacer, from: 0, to: 3_200) == text)
  }

  @Test("what waits shows once the reply ends")
  func drains() {
    var pacer = TextPacer()
    let text = "one two three four five six seven eight nine ten"
    pacer.take(text, ended: false, at: .zero)
    pacer.take(text, ended: true, at: .milliseconds(50))
    #expect(run(&pacer, from: 60, to: 60) == text)
    #expect(!pacer.isWaiting)
  }

  @Test("replaced text shows at once")
  func replaced() {
    var pacer = TextPacer()
    pacer.take("First try ", ended: false, at: .zero)
    pacer.take("Something else", ended: false, at: .milliseconds(10))
    #expect(pacer.shown == "Something else")
  }

  @Test(
    "half-written markdown never shows",
    arguments: [
      ("Say **bold words ", "Say "),
      ("See [the page](https://exa ", "See "),
      ("Run `swift build ", "Run "),
      ("Text\n\n```swift", "Text\n\n"),
      ("Title\n\n## ", "Title\n\n"),
      ("| a | b |\n", ""),
    ])
  func neverHalfAMark(text: String, expected: String) {
    var pacer = TextPacer()
    pacer.take(text, ended: false, at: .zero)
    #expect(run(&pacer, from: 0, to: 2_400) == expected)
  }

  @Test("closed marks and lone characters show")
  func closedMarks() {
    var pacer = TextPacer()
    let text = "A **bold** move, 2 * 3 is [1] and [a](b) done "
    pacer.take(text, ended: false, at: .zero)
    #expect(run(&pacer, from: 0, to: 2_400) == text)
  }

  @Test("pieces split at blank lines, but not inside fences or lists")
  func pieces() {
    let text = "Intro\n\n- one\n\n- two\n\n```\na\n\nb\n```\n\nThe end of it."
    #expect(MarkdownPieces(text).all == ["Intro", "- one\n\n- two", "```\na\n\nb\n```", "The end of it."])
  }

  @Test("growing pieces match the whole text's")
  func growingPieces() {
    let text = "Intro line\n\n- one item\n\n- two item\n\n1. first\n\nAfter the lists comes prose."
    var grown = MarkdownPieces()
    var prefix = ""
    for character in text {
      prefix.append(character)
      grown.extend(to: prefix)
    }
    #expect(grown.all == MarkdownPieces(text).all)
  }
}
