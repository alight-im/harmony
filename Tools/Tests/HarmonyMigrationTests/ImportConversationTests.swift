import HarmonyCore
import Testing

@testable import HarmonyMigration

@Suite("Import: conversations and messages")
struct ImportConversationTests {
  private let owner = V1Fixture.owner

  @Test func conversationFieldsAreMapped() async throws {
    try await ImportedWorld.with { world in
      let branching = try await world.conversation(V1Fixture.branching)
      #expect(branching.title == "Branches")
      #expect(branching.project == nil)
      #expect(branching.kind == .chat)
      #expect(branching.pinned == 280 && branching.archived == nil)
      #expect(branching.unread)
      #expect(branching.lastReply == 290)
      #expect(branching.runState == .idle)
      #expect(branching.modelRoute == ModelRoute(provider: "anthropic", model: "claude-x"))
      #expect(branching.thinking == "high")
      #expect(branching.activeLeaf == "b-a2")
      #expect(branching.folder == nil)
      #expect(branching.created == 20 && branching.updated == 300)

      let stuck = try await world.conversation(V1Fixture.stuck)
      #expect(stuck.archived == 600 && stuck.pinned == nil)
      #expect(stuck.project == V1Fixture.research)
      #expect(stuck.unread)

      let empty = try await world.conversation(V1Fixture.empty)
      #expect(empty.modelRoute == nil && empty.thinking == nil && empty.activeLeaf == nil && empty.lastReply == nil)
      #expect(!empty.unread)

      let deleted = try await world.rows { try await $0.find(ConversationRecord.Key(owner: owner, conversation: V1Fixture.deleted)) }
      #expect(deleted == nil)
    }
  }

  @Test func theWorkConversationKeepsItsFolderAndContext() async throws {
    try await ImportedWorld.with { world in
      let tools = try await world.conversation(V1Fixture.tools)
      #expect(tools.kind == .work)
      #expect(tools.folder == "/srv/app")
      #expect(tools.activeLeaf == "tool-a2")
      let context = try await world.rows { try await $0.find(ConversationContextRecord.Key(owner: owner, conversation: V1Fixture.tools)) }
      #expect(context == ConversationContextRecord(owner: owner, conversation: V1Fixture.tools, prompt: 1200, output: 300, route: ModelRoute(provider: "anthropic", model: "claude-y"), at: 401))
    }
  }

  @Test func theBranchKeepsBothSiblingsAndTheLastRecordWins() async throws {
    try await ImportedWorld.with { world in
      let first = try await world.message("b-u1", in: V1Fixture.branching)
      #expect(first.text == "Why is the sky blue? (edited)")
      #expect(first.parent == nil && first.role == .user && first.state == .sent)
      let original = try await world.message("b-u2", in: V1Fixture.branching)
      let edited = try await world.message("b-u2e", in: V1Fixture.branching)
      #expect(original.parent == "b-a1" && edited.parent == "b-a1")
      #expect(edited.text == "And at sunset, with line\nbreaks \"quoted\"?")
      #expect(try await world.message("b-a2", in: V1Fixture.branching).parent == "b-u2e")
      let count = try await world.rows { try await $0.count(.messages, where: [.equals("owner", owner), .equals("conversation", V1Fixture.branching)]) }
      #expect(count == 5)
    }
  }

  @Test func reasoningAndTextBlocksKeepWhatProvidersNeed() async throws {
    try await ImportedWorld.with { world in
      let answer = try await world.message("b-a1", in: V1Fixture.branching)
      #expect(answer.role == .assistant)
      #expect(answer.text == "Because of Rayleigh scattering.\n\nSecond paragraph.")
      #expect(answer.thinking == "Thinking about scattering.")
      #expect(answer.model == ModelRoute(provider: "anthropic", model: "claude-x"))
      #expect(
        answer.blocks == [
          MessageBlock(kind: .reasoning, text: "Thinking about scattering.", signature: "sig-1", origin: "responses", fullReasoning: true),
          MessageBlock(kind: .text, text: "Because of Rayleigh scattering.", phase: "final_answer"),
          MessageBlock(kind: .text, text: "Second paragraph."),
        ])
      #expect(try await world.message("b-u1", in: V1Fixture.branching).blocks.isEmpty)
    }
  }

  @Test func toolMessagesFoldIntoTheAssistantMessage() async throws {
    try await ImportedWorld.with { world in
      let call = try await world.message("tool-a1", in: V1Fixture.tools)
      #expect(call.parent == "tool-u1")
      #expect(call.thinking == "I should look." && call.text == "Looking.")
      #expect(call.blocks.map(\.kind) == [.reasoning, .text, .call, .call, .call])
      #expect(call.blocks[0].signature == nil && call.blocks[0].fullReasoning == false)
      #expect(call.blocks[2].call == "call-1")
      #expect(
        call.parts == [
          MessagePart(call: "call-1", tool: "list_files", input: "{\"path\":\".\"}", output: "a.txt\nb.txt", state: .completed),
          MessagePart(call: "call-2", tool: "read_file", input: "{\"path\":\"x\"}", error: "no such file", state: .failed),
          MessagePart(call: "call-3", tool: "stat", input: "{}", state: .failed),
        ])
      // The message after the Tool message hangs off the assistant message now.
      #expect(try await world.message("tool-a2", in: V1Fixture.tools).parent == "tool-a1")
      let gone = try await world.rows { try await $0.find(MessageRecord.Key(owner: owner, conversation: V1Fixture.tools, message: "tool-t1")) }
      #expect(gone == nil)
      let system = try await world.message("tool-s1", in: V1Fixture.tools)
      #expect(system.role == .system && system.parent == nil && system.text == "A system note.")
      #expect(world.summary.counts["skipped.orphan-tool-messages"] == 1)
      #expect(world.summary.counts["skipped.orphan-tool-results"] == 1)
      #expect(world.summary.counts["warnings.dangling-parents"] == 1)
    }
  }

  @Test func statusesMapAndAStuckStreamKeepsItsPartialText() async throws {
    try await ImportedWorld.with { world in
      let stuck = try await world.message("stuck-a1", in: V1Fixture.stuck)
      #expect(stuck.state == .failed && stuck.text == "Half of an ans")
      #expect(stuck.failure == MessageFolding.streamingFailure)
      let stopped = try await world.message("stuck-a2", in: V1Fixture.stuck)
      #expect(stopped.state == .cancelled && stopped.text == "Stopp" && stopped.failure == nil && stopped.model == nil)
      let failed = try await world.message("stuck-a3", in: V1Fixture.stuck)
      #expect(failed.state == .failed && failed.failure == nil)
      #expect(try await world.conversation(V1Fixture.stuck).activeLeaf == "stuck-a1")
    }
  }

  @Test func attachmentsPointAtTheFileStore() async throws {
    try await ImportedWorld.with { world in
      let user = try await world.message("stuck-u1", in: V1Fixture.stuck)
      #expect(user.attachments.count == 3)
      #expect(user.attachments[0].kind == .image)
      #expect(user.attachments[0].location == "files/\(owner)/\(V1Fixture.uploaded)")
      #expect(user.attachments[0].mimeType == "image/png" && user.attachments[0].size == V1Fixture.uploadedBytes.count)
      #expect(user.attachments[1].kind == .file && user.attachments[1].location == "files/\(owner)/\(V1Fixture.derived)")
      #expect(user.attachments[2].location == nil)
      #expect(world.summary.counts["warnings.attachment-bytes-missing"] == 1)
    }
  }

  @Test func theSecondAccountIsImportedUnderItsOwnOwner() async throws {
    try await ImportedWorld.with { world in
      let chat = "00000000-0000-4000-8000-0000000000b2"
      let conversation = try await world.conversation(chat, owner: V1Fixture.other)
      #expect(conversation.title == "Hi" && !conversation.unread && conversation.activeLeaf == "ub-a1")
      #expect(try await world.message("ub-a1", in: chat, owner: V1Fixture.other).text == "Hi!")
      let wrongOwner = try await world.rows { try await $0.find(ConversationRecord.Key(owner: owner, conversation: chat)) }
      #expect(wrongOwner == nil)
    }
  }
}
