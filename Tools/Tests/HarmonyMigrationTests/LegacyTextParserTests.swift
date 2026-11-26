import Testing

@testable import HarmonyMigration

@Suite("V1 value text")
struct LegacyTextParserTests {
  private func parse(_ text: String) -> LegacyValue? {
    LegacyTextParser.parse(ArraySlice(Array(text.utf8)))?.value
  }

  @Test func readsScalars() {
    #expect(parse("42") == .int(42))
    #expect(parse("-7") == .int(-7))
    #expect(parse("1.5") == .float(1.5))
    #expect(parse("2.0") == .float(2))
    #expect(parse("1e3") == .float(1000))
    #expect(parse("true") == .bool(true))
    #expect(parse("false") == .bool(false))
    #expect(parse(".None") == .null)
    #expect(parse("0xdeadBEEF") == .bytes([0xDE, 0xAD, 0xBE, 0xEF]))
  }

  @Test func readsTextWithEscapes() {
    #expect(parse(#""a\nb\t\"q\"\\ \r""#) == .text("a\nb\t\"q\"\\ \r"))
    #expect(parse(#""héllo 🌍""#) == .text("héllo 🌍"))
  }

  @Test func readsListsObjectsAndVariants() throws {
    #expect(parse("[1, 2, 3,]") == .list([.int(1), .int(2), .int(3)]))
    #expect(parse("[ ]") == .list([]))
    let object = try #require(parse(#"Message { id: "m", status: .Streaming, outputs: [Text { text: "x" }], n: 3 }"#))
    #expect(object.tag == "Message")
    #expect(object.text("id") == "m")
    #expect(object.field("status")?.tag == "Streaming")
    #expect(object.field("outputs")?.items.first?.text("text") == "x")
    #expect(object.int("n") == 3)
    #expect(object.text("n", default: "none") == "none")
    #expect(parse("Empty { }")?.tag == "Empty")
    #expect(parse(".Pair(1, \"a\")") == .variant(name: "Pair", payload: [.int(1), .text("a")]))
    #expect(parse(".Plain") == .variant(name: "Plain", payload: []))
  }

  @Test func firstFieldWinsOnADuplicateName() throws {
    let object = try #require(parse(#"X { a: 1, a: 2 }"#))
    #expect(object.int("a") == 1)
  }

  @Test(arguments: [
    #""unterminated"#, #""bad \q escape""#, "[1, 2", "Tag { a: }", "Tag { a 1 }", "1 2", "", "nan", "0xabc", "{",
    "99999999999999999999", ".",
  ])
  func rejectsMalformedText(_ text: String) {
    #expect(parse(text) == nil)
  }

  @Test func rejectsRunawayNesting() {
    #expect(parse(String(repeating: "[", count: 300) + String(repeating: "]", count: 300)) == nil)
  }

  @Test func flagsInvalidUTF8() throws {
    var bytes = Array(#""ok "#.utf8)
    bytes += [0xFF, 0xFE]
    bytes += Array(#"""#.utf8)
    let parsed = try #require(LegacyTextParser.parse(ArraySlice(bytes)))
    #expect(parsed.lossy)
    #expect(parsed.value == .text("ok \u{FFFD}\u{FFFD}"))
  }

  @Test func checksumMatchesTheKnownValue() {
    #expect(LegacyCRC32.checksum(ArraySlice(Array("123456789".utf8))) == 0xCBF4_3926)
    #expect(LegacyCRC32.checksum([]) == 0)
  }
}
