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

  @Test("a part reads an argument by the first name it has, and nothing before fields were kept")
  func partField() {
    let fields = ToolCallText.fields(.object(["file_path": .string("a.swift"), "replace_all": .bool(true)]))
    let part = MessagePart(call: "1", tool: "str_replace", input: "", fields: fields, state: .completed)
    #expect(part.field("path", "file_path") == "a.swift")
    #expect(part.field("replace_all") == "yes")
    #expect(part.field("missing") == nil)
    let stored = MessagePart(call: "2", tool: "str_replace", input: #"{"path":"a.swift"}"#, state: .completed)
    #expect(stored.field("path") == nil)
  }
}
