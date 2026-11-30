@testable import HarmonyCore
import Testing

@Suite("Conversation event ordering")
struct ConversationEventDeliveryTests {
  @Test("adjacent monitor output is combined")
  func combinesAdjacentOutput() {
    let first = ConversationEvent(event: "1", kind: .monitorOutput, source: "job", text: "first", at: 1)
    let second = ConversationEvent(event: "2", kind: .monitorOutput, source: "job", text: "second", at: 2)

    let events = ConversationEventDelivery.adding(second, to: [first])
    #expect(events.count == 1)
    #expect(events.first?.text == "first\nsecond")
  }

  @Test("output after another event stays after it")
  func preservesInterveningEvents() {
    let first = ConversationEvent(event: "1", kind: .monitorOutput, source: "job", text: "first", at: 1)
    let report = ConversationEvent(event: "2", kind: .subagentReport, text: "report", at: 2)
    let second = ConversationEvent(event: "3", kind: .monitorOutput, source: "job", text: "second", at: 3)

    let events = ConversationEventDelivery.adding(second, to: [first, report])
    #expect(events.map(\.event) == ["1", "2", "3"])
    #expect(events.map(\.text) == ["first", "report", "second"])
  }
}
