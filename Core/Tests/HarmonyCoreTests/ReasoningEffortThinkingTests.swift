import AI
import HarmonyCore
import Testing

@Suite("Thinking levels")
struct ReasoningEffortThinkingTests {
  @Test func catalogLevelsBecomeEfforts() {
    #expect(ReasoningEffort(thinking: "low") == .low)
    #expect(ReasoningEffort(thinking: "Medium") == .medium)
    #expect(ReasoningEffort(thinking: "xhigh") == .xhigh)
    #expect(ReasoningEffort(thinking: "instant") == .off)
  }

  @Test func autoAndUnknownLevelsLeaveTheDefault() {
    #expect(ReasoningEffort(thinking: "auto") == nil)
    #expect(ReasoningEffort(thinking: "turbo") == nil)
  }
}
