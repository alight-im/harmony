import Foundation
import HarmonyCore
import KwiftDB
import ModelBoard
@testable import HarmonyWorker
import Testing

/// A conversation is named after its first reply, unless renamed meanwhile
/// (docs/DATA.md, Titles).
@Suite("Conversation titles")
struct ConversationTitleTests {
  @Test func duplicateTitleEndpointsDoNotDisplaceTheReplyModel() {
    let primary = WorkerRig.model
    let secondary = BackgroundModelFallbackTests.model(for: BackgroundModelFallbackTests.background)
    let selected = ConversationTitler.distinctModels([primary, primary, secondary])
    #expect(selected == [primary, secondary])
    let elapsed = ContinuousClock().measure {
      for _ in 0..<10_000 {
        let routes = ConversationTitler.distinctModels([primary, secondary, primary])
        precondition(routes.first == primary && routes.last == secondary)
      }
    }
    print("Title endpoint selection", elapsed)
  }

  @Test("when the title model fails, automatic and requested titles come from the reply's model")
  func titlesOnTheReplyModel() async throws {
    let refused = ScriptedResponse.status(
      403, body: #"{"type":"error","error":{"type":"permission_error","message":"unavailable"}}"#)
    let rig = try await WorkerRig(responses: [
      .stream(AnthropicWire.answer("Routes map paths to handlers.")),
      refused, .stream(AnthropicWire.answer("Automatic title")),
      refused, .stream(AnthropicWire.answer("Requested title")),
    ])
    let route = BackgroundModelFallbackTests.background
    try await rig.harness.server.change { run in
      try await HarmonyRows(run).save(PreferencesRecord(
        owner: Chat.owner, titleModel: route, updated: Chat.now()))
    }
    let titler = ConversationTitler(
      server: rig.harness.server, database: rig.harness.database, harness: rig.agent,
      prompts: try AgentPromptLibrary(markdown: WorkerRig.titleSections),
      model: { BackgroundModelFallbackTests.model(for: $0) })
    let worker = ReplyWorker(
      server: rig.harness.server, database: rig.harness.database, harness: rig.agent,
      configuration: WorkerConfiguration(
        instance: "a", liveMembers: { ["a"] },
        profile: { _, _ in AgentProfile(model: WorkerRig.model) },
        titler: titler, resolveModel: { BackgroundModelFallbackTests.model(for: $0) }))
    let chat = try await rig.chat("c1")
    let key = ConversationRecord.Key(owner: Chat.owner, conversation: "c1")
    try await withWorkers([worker]) {
      try await chat.send(command: "k1", message: "m1", text: "How do routes work?")
      try await Eventually.until("the automatic title") {
        try await rig.harness.find(key)?.generatedTitle == "Automatic title"
      }
      try await chat.retitle(command: "t1")
      try await Eventually.until("the requested title") {
        try await rig.harness.find(key)?.generatedTitle == "Requested title"
      }
    }
    let bodies = await rig.provider.bodies
    try #require(bodies.count == 5)
    #expect(bodies.map { $0.contains(route.model) } == [false, true, false, true, false])
    await rig.harness.close()
  }

  @Test("a second reply completes while the first reply's title request is stalled, and its newer title wins")
  func nextReplyWhileNaming() async throws {
    let title = Latch()
    defer { title.open() }
    let rig = try await WorkerRig(responses: [
      .stream(AnthropicWire.answer("First answer")),
      .stream([.pause(title)] + AnthropicWire.answer("Generated title")),
      .stream(AnthropicWire.answer("Second answer")),
      .stream(AnthropicWire.answer("Second title")),
    ])
    let chat = try await rig.chat("c1")
    try await withWorkers([rig.worker("a", members: ["a"], titler: try rig.titler())]) {
      try await chat.send(command: "k1", message: "m1", text: "First question")
      try await Eventually.until("the title request to start") { await rig.provider.requests == 2 }
      let replies = try await chat.replies()
      let first = try #require(replies.first)
      #expect(first.state == .sent)
      try await chat.send(command: "k2", message: "m2", parent: first.message, text: "Second question")
      try await Eventually.until("the second reply to finish before the title request") {
        try await chat.replies().contains { $0.parent == "m2" && $0.state == .sent }
      }
      let key = ConversationRecord.Key(owner: Chat.owner, conversation: "c1")
      try await Eventually.until("the second reply to title the conversation") {
        try await rig.harness.find(key)?.title == "Second title"
      }
      // The stalled first title, once it answers, is refused: it replaces only
      // the title its reply began with (see `renameWins`).
      title.open()
    }
    await rig.harness.close()
  }

  @Test("the first reply names the conversation with the title model's cleaned answer")
  func firstReplyNames() async throws {
    let rig = try await WorkerRig(responses: [
      .stream(AnthropicWire.answer("Lifetimes tie borrows to scopes.")),
      .stream(AnthropicWire.answer("**Rust Lifetimes Explained.**")),
    ])
    let chat = try await rig.chat("c1")
    let key = ConversationRecord.Key(owner: Chat.owner, conversation: "c1")

    try await withWorkers([rig.worker("a", members: ["a"], titler: try rig.titler())]) {
      try await chat.send(command: "k1", message: "m1", text: "How do Rust lifetimes work?")
      try await Eventually.until("the conversation to be named") {
        try await rig.harness.find(key)?.title == "Rust Lifetimes Explained"
      }
    }
    await rig.harness.close()
  }

  @Test("a title is written only over the title the reply began with")
  func renameWins() async throws {
    let rig = try await WorkerRig(responses: [])
    let chat = try await rig.chat("c1")
    try await chat.send(command: "k1", message: "m1", text: "hi")
    let key = ConversationRecord.Key(owner: Chat.owner, conversation: "c1")
    let server = rig.harness.server

    let renamed = ConversationTitleWrite(owner: Chat.owner, conversation: "c1", replacing: "Before", title: "Named")
    #expect(try await server.call(.conversationTitle, renamed, answer: Bool.self) == false)
    #expect(try await rig.harness.find(key)?.title == "Chat")

    let current = ConversationTitleWrite(owner: Chat.owner, conversation: "c1", replacing: "Chat", title: "Named")
    #expect(try await server.call(.conversationTitle, current, answer: Bool.self))
    // Run twice, the write still answers that the title is the written one.
    #expect(try await server.call(.conversationTitle, current, answer: Bool.self))
    #expect(try await rig.harness.find(key)?.title == "Named")
    #expect(try await rig.harness.find(key)?.generatedTitle == "Named")
    await rig.harness.close()
  }

  @Test("the title model is asked for two to five words")
  func twoToFiveWords() throws {
    let prompts = try AgentPromptLibrary.loadBundled()
    #expect(try prompts.render(section: "title").contains("two to five words"))
  }

  @Test("titles follow the first and second messages, then pauses from the fifth on, never in Work after the second")
  func schedule() {
    #expect(ConversationTitleSchedule.timing(userMessages: 1, kind: .chat) == .now)
    #expect(ConversationTitleSchedule.timing(userMessages: 2, kind: .chat) == .now)
    #expect(ConversationTitleSchedule.timing(userMessages: 3, kind: .chat) == nil)
    #expect(ConversationTitleSchedule.timing(userMessages: 4, kind: .chat) == nil)
    #expect(ConversationTitleSchedule.timing(userMessages: 5, kind: .chat) == .afterIdle)
    #expect(ConversationTitleSchedule.timing(userMessages: 9, kind: .chat) == .afterIdle)
    #expect(ConversationTitleSchedule.timing(userMessages: 2, kind: .work) == .now)
    #expect(ConversationTitleSchedule.timing(userMessages: 5, kind: .work) == nil)
  }

  @Test("a renamed conversation is never titled again")
  func renamedStaysRenamed() {
    var conversation = ConversationRecord(owner: "o", conversation: "c", title: "Generated", created: 0, updated: 0)
    #expect(ConversationTitleSchedule.mayRetitle(conversation, userMessages: 2))
    #expect(!ConversationTitleSchedule.mayRetitle(conversation, userMessages: 5))
    conversation.generatedTitle = "Generated"
    #expect(ConversationTitleSchedule.mayRetitle(conversation, userMessages: 5))
    conversation.title = "Mine"
    #expect(!ConversationTitleSchedule.mayRetitle(conversation, userMessages: 5))
  }

  @Test("answers are cleaned like V1's, and moderation verdicts are refused")
  func cleaning() {
    #expect(ConversationTitleText.cleaned("## **Trip Planning.**\nmore") == "Trip Planning")
    #expect(ConversationTitleText.cleaned("'Quoted'") == "Quoted")
    #expect(ConversationTitleText.cleaned("  ") == nil)
    #expect(ConversationTitleText.cleaned("User Safety: safe") == nil)
    #expect(ConversationTitleText.cleaned("unsafe") == nil)
    // Kept whole up to 100 characters; longer ones are cut to 80 plus "...".
    let hundred = String(repeating: "abcd ", count: 20).trimmingCharacters(in: .whitespaces)
    #expect(ConversationTitleText.cleaned(hundred) == hundred)
    let long = String(repeating: "word ", count: 30)
    #expect(ConversationTitleText.cleaned(long)?.count == 83)
  }
}
