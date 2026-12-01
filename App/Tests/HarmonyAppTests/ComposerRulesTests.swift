import Testing

@testable import HarmonyApp

@Suite struct ComposerRulesTests {
  @Test func sendsOnlyNonEmptyTextWhenIdle() {
    #expect(ComposerRules.canSend(draft: "hi", isReplying: false))
    #expect(!ComposerRules.canSend(draft: " \n ", isReplying: false))
    #expect(!ComposerRules.canSend(draft: "hi", isReplying: true))
  }

  @Test func outgoingTrimsWhitespace() {
    #expect(ComposerRules.outgoing("  hello\n") == "hello")
  }
}
