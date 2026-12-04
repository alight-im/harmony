import HarmonyCore
import Testing

/// The person's memory reaches the model through the `agent.memory` section.
@Suite("Agent memory prompt")
struct AgentMemoryPromptTests {
  @Test("the memory section carries the profile and the page index")
  func rendersMemory() throws {
    let library = try AgentPromptLibrary.loadBundled()
    let pages = [
      AgentMemory.indexLine(id: "harmony", title: "Harmony", summary: "The assistant app"),
      AgentMemory.indexLine(id: "notes", title: "Notes", summary: ""),
    ].joined(separator: "\n")
    let text = try library.render(section: AgentPromptLibrary.memorySection, values: ["profile": "## Profile\nLikes Swift.", "pages": pages])
    #expect(text.contains("<memory>"))
    #expect(text.contains("What Harmony remembers about the person:\n## Profile\nLikes Swift."))
    #expect(text.contains("Memory pages (read with read_memory_page):\n- [[harmony]] Harmony: The assistant app\n- [[notes]] Notes"))
  }

  @Test("how to talk with the person says who wrote what, and the librarian has a place for it outside the profile")
  func conversationInstructions() throws {
    let library = try AgentPromptLibrary.loadBundled()
    let wishes = ConversationInstructions(written: " Be blunt.\n", learned: nil)
    #expect(!wishes.isEmpty && ConversationInstructions(written: " ", learned: "").isEmpty)
    let text = try library.render(
      section: AgentPromptLibrary.conversationInstructionsSection, values: ["written": wishes.written, "learned": "- No lists."])
    #expect(text.contains("Written by the person:\nBe blunt.") && text.contains("conversations:\n- No lists."))
    let memory = try AgentPromptLibrary.loadMemoryPrompts()
    let place = try memory.render(
      section: "memory.librarian.conversation-instructions", values: ["learned": "- No lists.", "written": "Be blunt."])
    #expect(place.contains("update_conversation_instructions"))
    #expect(!(try memory.render(section: "memory.librarian", values: ["task": "", "voice": ""])).contains("## Communication"))
    #expect(try memory.render(section: "memory.librarian.pages", values: [:]).contains("NEVER create or update a page that is a profile"))
  }

  @Test("the librarian's prompts keep the profile's level-two domains inside one section")
  func librarianPrompts() throws {
    let library = try AgentPromptLibrary.loadMemoryPrompts()
    let text = try library.render(section: "memory.librarian", values: ["task": "Do the task.", "voice": "Voice: concise."])
    #expect(text.contains("Do the task."))
    #expect(text.contains("## Profile: preferred name"))
    #expect(text.contains("(8) Memory pages hold long, detailed notes."))
  }


  @Test("every personality has a reply charter and a memory voice")
  func personalities() throws {
    let prompts = try AgentPromptLibrary.loadBundled()
    let memory = try AgentPromptLibrary.loadMemoryPrompts()
    for personality in Personality.allCases {
      let reply = try prompts.render(section: personality.promptSection, values: ["memory": "MEMORY"])
      #expect(reply.contains("MEMORY"), "\(personality.rawValue) should end in the shared memory rules")
      #expect(!(try memory.render(section: "memory.voice.\(personality.rawValue)", values: [:])).isEmpty)
      #expect(!personality.title.isEmpty)
      #expect(!personality.details.isEmpty)
    }
    #expect(Personality.standard == .friendly)
  }

  @Test("every memory tool has its description")
  func toolDescriptions() throws {
    let library = try AgentPromptLibrary.loadBundled()
    for name in ["read_memory_page", "search_memories", "remember", "revise_memory", "save_memory_page", "update_memory_page", "file_memories", "update_conversation_instructions", "watch_list", "check_tasks"] {
      #expect(!(try library.toolDescription(named: name)).isEmpty)
    }
  }

  @Test("a value holding braces is not taken for a missing marker")
  func bracesInValues() throws {
    let library = try AgentPromptLibrary.loadBundled()
    let text = try library.render(
      section: AgentPromptLibrary.defaultAgentSection,
      values: ["project": "", "conversation_summary": "", "memory": "Uses {{name}} templates."]
    )
    #expect(text.contains("Uses {{name}} templates."))
  }

  @Test("a marker without a value still fails")
  func missingValue() throws {
    let library = try AgentPromptLibrary.loadBundled()
    #expect(throws: (any Error).self) {
      try library.render(section: AgentPromptLibrary.defaultAgentSection, values: ["project": "", "conversation_summary": ""])
    }
  }
}
