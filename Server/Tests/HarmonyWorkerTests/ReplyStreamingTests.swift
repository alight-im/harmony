import HarmonyCore
import Testing

/// A reply is claimed, streamed into the messages query, and settled
/// (docs/DATA.md, Streaming replies and Worker).
@Suite("Reply streaming")
struct ReplyStreamingTests {
  @Test("a sent message is answered, streamed while it runs, and settled with its usage")
  func answered() async throws {
    let held = Latch()
    let rig = try await WorkerRig(responses: [
      .stream(
        [
          AnthropicWire.start(inputTokens: 10),
          AnthropicWire.openThinking(0), AnthropicWire.thinking(0, "Hmm"), AnthropicWire.close(0),
          AnthropicWire.openText(1), AnthropicWire.text(1, "Hel"), AnthropicWire.text(1, "lo"),
          .pause(held),
          AnthropicWire.text(1, " world"), AnthropicWire.close(1),
        ] + AnthropicWire.finish(outputTokens: 7))
    ])
    let chat = try await rig.chat("c1")

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await chat.send(command: "k1", message: "m1", text: "hi")

      try await Eventually.until("the streamed text and thinking to show in the messages query") {
        let reply = try await chat.replies().first
        return reply?.text == "Hello" && reply?.thinking == "Hmm"
      }
      let streaming = try #require(try await chat.replies().first)
      #expect(streaming.state == .streaming)
      #expect(streaming.parent == "m1")
      let running = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k1")))
      #expect(running.state == .running)
      #expect(running.instance == "a")
      let busy = try #require(try await rig.harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c1")))
      #expect(busy.runState == .running)

      held.open()
      try await Eventually.until("the reply to be sent") {
        try await chat.replies().first?.state == .sent
      }
    }

    let reply = try #require(try await chat.replies().first)
    #expect(reply.text == "Hello world")
    #expect(reply.thinking == "Hmm")
    #expect(reply.usage == MessageUsage(input: 10, output: 7))
    #expect(reply.model == Chat.route)
    #expect(reply.textStream == nil)
    #expect(reply.thinkingStream == nil)
    let command = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k1")))
    #expect(command.state == .completed)
    let conversation = try #require(try await rig.harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c1")))
    #expect(conversation.runState == .idle)
    #expect(conversation.unread)
    #expect(conversation.lastReply != nil)
    #expect(conversation.activeLeaf == reply.message)
    await rig.harness.close()
  }

  @Test("a tool call is a running part until its result arrives, then a completed one")
  func toolCall() async throws {
    let held = Latch()
    let rig = try await WorkerRig(
      responses: [
        .stream(
          [
            AnthropicWire.start(inputTokens: 5),
            AnthropicWire.openTool(0, id: "toolu_1", name: "echo"),
            AnthropicWire.toolInput(0, fields: ["text": "ping", "description": "Echo ping back"]),
            AnthropicWire.close(0),
          ] + AnthropicWire.finish(reason: "tool_use", outputTokens: 4)),
        .stream(AnthropicWire.answer("The tool said ping.", inputTokens: 8, outputTokens: 6)),
      ],
      tools: [AgentTool.echo(waitingAt: held)]
    )
    let chat = try await rig.chat("c1")

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await chat.send(command: "k1", message: "m1", text: "use the tool")

      try await Eventually.until("the tool part to show as running") {
        try await chat.replies().first?.parts.first?.state == .running
      }
      let running = try #require(try await chat.replies().first?.parts.first)
      #expect(running.call == "toolu_1")
      #expect(running.tool == "echo")
      #expect(running.input.contains("ping"))
      // The added description is the call's purpose, not an argument of the tool.
      #expect(running.purpose == "Echo ping back")
      #expect(running.fields == [ToolCallField(name: "text", value: "ping")])
      #expect(running.output == nil)

      held.open()
      try await Eventually.until("the reply to be sent") {
        try await chat.replies().first?.state == .sent
      }
    }

    let reply = try #require(try await chat.replies().first)
    #expect(reply.parts.count == 1)
    #expect(reply.parts.first?.state == .completed)
    #expect(try #require(reply.parts.first?.output).contains("ping"))
    #expect(reply.text == "The tool said ping.")
    #expect(reply.usage == MessageUsage(input: 13, output: 10))
    #expect(await rig.provider.requests == 2)
    await rig.harness.close()
  }
}

/// A reply's blocks keep the order the model produced them in, while it
/// streams and once it is settled (docs/DATA.md, Message blocks).
@Suite("Reply blocks")
struct ReplyBlockOrderTests {
  @Test("thinking, text and tool calls keep their order while streaming and after")
  func ordered() async throws {
    let held = Latch()
    let rig = try await WorkerRig(
      responses: [
        .stream(
          [
            AnthropicWire.start(inputTokens: 5),
            AnthropicWire.openThinking(0), AnthropicWire.thinking(0, "Plan"), AnthropicWire.close(0),
            AnthropicWire.openText(1), AnthropicWire.text(1, "Let me check."), AnthropicWire.close(1),
            AnthropicWire.openTool(2, id: "toolu_1", name: "echo"),
            AnthropicWire.toolInput(2, fields: ["text": "ping", "description": "Echo ping back"]),
            AnthropicWire.close(2),
          ] + AnthropicWire.finish(reason: "tool_use", outputTokens: 4)),
        .stream(AnthropicWire.answer("The tool said ping.", inputTokens: 8, outputTokens: 6)),
      ],
      tools: [AgentTool.echo(waitingAt: held)]
    )
    let chat = try await rig.chat("c1")

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await chat.send(command: "k1", message: "m1", text: "use the tool")

      try await Eventually.until("the tool call to show after the text") {
        try await chat.replies().first?.streamedBlocks.map(\.kind) == [.reasoning, .text, .call]
      }
      let streaming = try #require(try await chat.replies().first)
      #expect(streaming.state == .streaming)
      #expect(streaming.streamedBlocks.map(\.text) == ["Plan", "Let me check.", nil])
      #expect(streaming.streamedBlocks.last?.call == "toolu_1")

      held.open()
      try await Eventually.until("the reply to be sent") {
        try await chat.replies().first?.state == .sent
      }
    }

    let reply = try #require(try await chat.replies().first)
    #expect(reply.blocks.map(\.kind) == [.reasoning, .text, .call, .text])
    #expect(reply.blocks.map(\.text) == ["Plan", "Let me check.", nil, "The tool said ping."])
    await rig.harness.close()
  }
}
