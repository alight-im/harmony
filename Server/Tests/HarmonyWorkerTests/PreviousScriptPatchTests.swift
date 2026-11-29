import Testing

@testable import HarmonyWorker

@Suite struct PreviousScriptPatchTests {
  typealias Edit = TunnelPatchAndRunInput.Edit

  @Test func editsApplyInOrder() throws {
    let script = "let x = 1\nprint(x)\n"
    let patched = try PreviousScriptPatch.apply(
      [Edit(find: "1", replace: "2"), Edit(find: "print(x)", replace: "print(x * 2)")], to: script)
    #expect(patched == "let x = 2\nprint(x * 2)\n")
  }

  @Test func aMissingMatchRunsNothing() {
    #expect(throws: PreviousScriptPatch.Failure.occurrences(edit: 0, expected: 1, found: 0)) {
      try PreviousScriptPatch.apply([Edit(find: "absent", replace: "x")], to: "print(1)")
    }
  }

  @Test func expectedOccurrencesMustMatchExactly() throws {
    #expect(throws: PreviousScriptPatch.Failure.occurrences(edit: 0, expected: 1, found: 2)) {
      try PreviousScriptPatch.apply([Edit(find: "a", replace: "b")], to: "a a")
    }
    #expect(try PreviousScriptPatch.apply([Edit(find: "a", replace: "b", expectedOccurrences: 2)], to: "a a") == "b b")
  }

  @Test func noEditsIsRefused() {
    #expect(throws: PreviousScriptPatch.Failure.noEdits) { try PreviousScriptPatch.apply([], to: "print(1)") }
  }
}
