import Foundation
import HSRText
import Testing

/// HSR's trimming against Foundation's, which it replaces in Apps' modules.
struct TextTrimmingTests {
  @Test func everyScalarIsTrimmedAsFoundationTrimsIt() {
    var spaces: [UInt32] = []
    var spacesAndNewlines: [UInt32] = []
    for value in 0...0x10FFFF as ClosedRange<UInt32> {
      guard let scalar = Unicode.Scalar(value) else { continue }
      let text = String(scalar) + "a" + String(scalar)
      if (text.trimmingWhitespace() == "a") != CharacterSet.whitespaces.contains(scalar) { spaces.append(value) }
      if (text.trimmingWhitespaceAndNewlines() == "a") != CharacterSet.whitespacesAndNewlines.contains(scalar) {
        spacesAndNewlines.append(value)
      }
    }
    #expect(spaces == [])
    #expect(spacesAndNewlines == [])
  }

  @Test(arguments: [
    "", " ", "a", " a b ", "\r\n a \r\n", " \u{301}a ", "a \u{301}", "\u{200B}\u{3000}x\t\u{2028}", "\n\n",
    "e\u{301} ",
  ])
  func mixedTextIsTrimmedAsFoundationTrimsIt(_ text: String) {
    #expect(
      Array(text.trimmingWhitespace().unicodeScalars)
        == Array(text.trimmingCharacters(in: .whitespaces).unicodeScalars))
    #expect(
      Array(text.trimmingWhitespaceAndNewlines().unicodeScalars)
        == Array(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars))
  }
}
