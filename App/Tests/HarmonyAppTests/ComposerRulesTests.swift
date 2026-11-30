import Testing

@testable import HarmonyApp

@Suite struct ComposerRulesTests {
  @Test func sendsOnlyNonEmptyTextWhenIdle() {
    #expect(ComposerRules.canSend(draft: "hi", isReplying: false))
    #expect(!ComposerRules.canSend(draft: " \n ", isReplying: false))
  }

  /// While a reply runs, text goes into it and files wait (docs/DATA.md, Steering).
  @Test func sendsTextIntoARunningReply() {
    #expect(ComposerRules.canSend(draft: "hi", isReplying: true))
    #expect(!ComposerRules.canSend(draft: " ", isReplying: true))
    #expect(!ComposerRules.canSend(draft: "hi", isReplying: true, hasAttachments: true))
    #expect(ComposerRules.stops(isReplying: true))
    #expect(!ComposerRules.stops(isReplying: true, draft: "hi"))
    #expect(!ComposerRules.stops(isReplying: false))
  }

  @Test func outgoingTrimsWhitespace() {
    #expect(ComposerRules.outgoing("  hello\n") == "hello")
  }
}
