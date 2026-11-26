import HarmonyCore
import Kten
import Testing

/// Tool arguments and results read as text, not as Swift descriptions.
@Suite("Tool call text")
struct ToolCallTextTests {
  @Test("text stays itself, lists go one a line and objects as name: value lines")
  func readable() {
    #expect(ToolCallText.text(.string("hello\nworld")) == "hello\nworld")
    #expect(ToolCallText.text(.array([.string("a"), .string("b")])) == "- a\n- b")
    #expect(ToolCallText.text(.object(["mode": .string("basic"), "full": .bool(true)])) == "full: yes\nmode: basic")
    #expect(
      ToolCallText.text(.object(["queries": .array([.string("x"), .string("y")])])) == "queries:\n  - x\n  - y")
  }

  @Test("fields follow the schema's order, then the rest by name, without empty ones")
  func fieldsInOrder() {
    let arguments = KtenValue.object([
      "mode": .string("basic"), "objective": .string("find it"), "extra": .signed(2), "gone": .null,
    ])
    let fields = ToolCallText.fields(arguments, order: ["objective", "mode"])
    #expect(fields.map(\.name) == ["objective", "mode", "extra"])
    #expect(fields.first?.value == "find it")
  }
}
