import CoreGraphics
import HarmonyCore
import Testing

@testable import HarmonyApp

struct ChatLogicTests {
  @Test func greetingFollowsTheHour() {
    #expect(Greeting(hour: 8, displayName: "Ada Lovelace") == Greeting(hour: 11, displayName: "Ada Lovelace"))
    #expect(Greeting(hour: 8, displayName: nil).timeOfDay == "Good morning")
    #expect(Greeting(hour: 13, displayName: nil).timeOfDay == "Good afternoon")
    #expect(Greeting(hour: 19, displayName: nil).timeOfDay == "Good evening")
    #expect(Greeting(hour: 2, displayName: nil).timeOfDay == "Good night")
    #expect(Greeting(hour: 8, displayName: "Ada Lovelace").firstName == "Ada")
    #expect(Greeting(hour: 8, displayName: nil).firstName == "")
  }

  @Test func activityTitles() {
    let call = MessagePart(call: "1", tool: "read_file", input: "path: a.swift", state: .completed)
    #expect(MessageActivity(thinking: "", calls: [], working: true).title == "Thinking")
    #expect(MessageActivity(thinking: "", calls: [call], working: true).title == "Thinking, using 1 tool")
    #expect(MessageActivity(thinking: "hm", calls: [], working: false).title == "Thought")
    #expect(MessageActivity(thinking: "hm", calls: [call, call], working: false).title == "Thought, used 2 tools")
    #expect(MessageActivity(thinking: "", calls: [call], working: false).title == "Used 1 tool")
    #expect(MessageActivity(thinking: "", calls: [], working: false).isEmpty)
  }

  @Test func toolCallWording() {
    #expect(ToolCallVerb(toolName: "read_file") == .read)
    #expect(ToolCallVerb(toolName: "grep") == .search)
    #expect(ToolCallVerb(toolName: "mystery") == .tool)
    let call = MessagePart(call: "1", tool: "read_file", input: "", state: .running)
    #expect(call.toolLabel == "Read File")
    #expect(call.summary == "Read File")
    let withInput = MessagePart(call: "2", tool: "command", input: "ls -la\nmore", state: .running)
    #expect(withInput.summary == "ls -la")
  }

  @Test func scrollFollowsOnlyWhileTheUserIsNearTheBottom() {
    #expect(ScrollFollowPolicy.shouldFollowBottom(distanceFromBottom: 10, isUserInteracting: true, wasFollowing: true, threshold: 120))
    #expect(!ScrollFollowPolicy.shouldFollowBottom(distanceFromBottom: 300, isUserInteracting: true, wasFollowing: true, threshold: 120))
    #expect(ScrollFollowPolicy.shouldFollowBottom(distanceFromBottom: 300, isUserInteracting: false, wasFollowing: true, threshold: 120))
  }

  @Test func editDiffParsesAStringReplacement() {
    let input = #"{"path":"a.swift","old_string":"x","new_string":"y\nz"}"#
    let diff = EditDiff.parse(toolName: "str_replace", input: input)
    #expect(diff?.additions == 2)
    #expect(diff?.deletions == 1)
  }

  @Test func markdownChunksKeepCodeBlocksApart() {
    let chunks = MarkdownChunk.split("Hello\n```\ncode\n```\nBye")
    #expect(chunks == [.prose("Hello"), .block("```\ncode\n```"), .prose("Bye")])
  }
}
