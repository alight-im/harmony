import AI
import Foundation
@testable import HarmonyCore
import Testing

/// A reply stopped while its tools ran leaves their calls unanswered; every
/// provider refuses such a history ("tool_use ids were found without
/// tool_result blocks"), so the harness answers them before the next turn.
@Suite("Stopped tool calls")
struct AgentStoppedCallTests {
  private let boundary = AgentAIBoundary()

  @Test("a call with no result after it gets one")
  func answersUnansweredCall() throws {
    let messages: [AI.Message] = [
      .user([.text(AI.TextPart("build it"))]),
      .assistant([.call(AI.ToolCall(id: "a", name: "run_script", input: .object([:])))]),
    ]
    let repaired = try AgentHarness.answeringStoppedCalls(messages, boundary: boundary)
    #expect(repaired.count == 3)
    guard case .toolResults(let results) = repaired[2] else {
      Issue.record("no results after the call")
      return
    }
    #expect(results.map(\.id) == ["a"])
  }

  @Test("results missing some of the calls gain the missing ones")
  func completesPartialResults() throws {
    let messages: [AI.Message] = [
      .user([.text(AI.TextPart("two things"))]),
      .assistant([
        .call(AI.ToolCall(id: "a", name: "run_script", input: .object([:]))),
        .call(AI.ToolCall(id: "b", name: "run_script", input: .object([:]))),
      ]),
      .toolResults([AI.ToolResult(id: "a", output: .string("done"))]),
    ]
    let repaired = try AgentHarness.answeringStoppedCalls(messages, boundary: boundary)
    #expect(repaired.count == 3)
    guard case .toolResults(let results) = repaired[2] else {
      Issue.record("the results are gone")
      return
    }
    #expect(results.map(\.id) == ["a", "b"])
  }

  @Test("a complete history stays as it is")
  func keepsCompleteHistory() throws {
    let messages: [AI.Message] = [
      .user([.text(AI.TextPart("one"))]),
      .assistant([.call(AI.ToolCall(id: "a", name: "run_script", input: .object([:])))]),
      .toolResults([AI.ToolResult(id: "a", output: .string("done"))]),
      .assistant([.text(AI.TextPart("ok"))]),
    ]
    #expect(try AgentHarness.answeringStoppedCalls(messages, boundary: boundary) == messages)
  }
}
