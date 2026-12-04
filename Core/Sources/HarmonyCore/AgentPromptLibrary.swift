import Foundation

/// Loads and renders the harness-owned Markdown prompt library.
///
/// Each prompt is one level-two Markdown section. The section name is metadata;
/// its body contains the complete model-facing instruction. Runtime values may
/// be inserted with `{{name}}` markers, but Swift source does not contain
/// fallback instruction text.
public struct AgentPromptLibrary: Sendable {
  /// Markdown heading used for the default agent system prompt.
  public static let defaultAgentSection = "agent"

  /// What every reply tool's added `description` argument asks the model for.
  /// The whole of the instructions for a model too small for the others.
  public static let smallContextSection = "agent.small-context"
  public static let toolCallDescriptionSection = "tool-call.description"

  /// Markdown heading of the paragraph that gives the model a project's
  /// description; the agent prompt takes it as `{{project}}`.
  public static let projectSection = "agent.project"
  public static let workSection = "agent.work"
  /// How a Work reply edits files: `StringReplace`, or `ApplyPatchV4A` for
  /// GPT-family models, each told only its own.
  public static let workEditingSection = "agent.work-editing"
  public static let workEditingV4ASection = "agent.work-editing-v4a"
  public static let bashSection = "agent.bash"
  public static let loadedToolsSection = "agent.loaded-tools"
  public static let machinesSection = "agent.machines"
  public static let workUpdateSection = "agent.work-update"
  public static let cutOffContinueSection = "agent.cut-off-continue"
  public static let compactedSummarySection = "agent.compacted-summary"
  /// The brief instructions of the light version of a reply.
  public static let lightSection = "agent.light"
  /// Its brief memory rules, around the main profile alone.
  public static let lightMemorySection = "agent.light-memory"
  /// What a Work folder's `AGENTS.md` and skills say: value `content`, built
  /// from the sections under it.
  public static let folderInstructionsSection = "agent.folder-instructions"
  public static let subagentSection = "agent.subagent"
  /// Where a sub-agent with a mount of its own works: value `path`.
  public static let subagentMountSection = "agent.subagent-mount"
  /// One event that is not the person's message (a sub-agent report, a
  /// monitor's output or end, a workspace sync), as the model reads it:
  /// values `kind` and `text` (docs/DATA.md, Conversation events).
  public static let eventSection = "agent.event"
  /// The user turn a reply continues with once its chat has switched to
  /// Work (docs/DATA.md, Chats that switch to Work).
  /// What a reply that goes on from a failed one is told.
  public static let failedReplyContinueSection = "agent.failed-reply-continue"
  public static let workSwitchContinueSection = "agent.work-switch-continue"

  /// Markdown heading of the memory instructions, the profile and the index of
  /// memory pages; the agent prompt takes it as `{{memory}}`.
  public static let memorySection = "agent.memory"

  /// Markdown heading of Work's memory instructions, the work profile and
  /// the index of work pages, which take `agent.memory`'s place in a Work
  /// conversation (docs/DATA.md, Work memory).
  public static let workMemorySection = "agent.work-memory"

  /// Markdown heading of how the person wants to be talked to, which every
  /// reply follows; it comes after the agent section
  /// (``ConversationInstructions``).
  public static let conversationInstructionsSection = "agent.conversation-instructions"

  /// Markdown heading of the part of the instructions that belongs to one
  /// conversation (its project and summary), which follows the agent
  /// section. The agent section is the same for every conversation, so a
  /// model's cached prefix covers it across conversations.
  public static let conversationSection = "agent.conversation"

  /// Markdown heading of instructions newer than the ones a conversation's
  /// cached prefix holds, given with the user's turn.
  public static let instructionsUpdateSection = "agent.instructions-update"

  /// Markdown heading of the memory changes a conversation has not been
  /// told yet, given with the user's turn; it takes them as `{{changes}}`.
  public static let memoryUpdateSection = "agent.memory-update"

  /// Markdown heading of one profile change in a memory update.
  public static let memoryUpdateProfileSection = "agent.memory-update.profile"

  /// Markdown heading of the pages a memory update adds or changes.
  public static let memoryUpdatePagesSection = "agent.memory-update.pages"

  /// Markdown heading of the pages a memory update deletes.
  public static let memoryUpdateDeletedPagesSection = "agent.memory-update.deleted-pages"

  /// Markdown heading of the whole current memory, given with the user's
  /// turn in place of a memory update that would be longer.
  public static let memoryReplaceSection = "agent.memory-replace"

  /// Markdown heading of the whole current Work memory, in place of a
  /// longer memory update in a Work conversation.
  public static let workMemoryReplaceSection = "agent.work-memory-replace"

  /// Markdown heading of a text file the user's turn carries.
  public static let attachmentTextSection = "attachment.text"

  /// Markdown heading of a file the user's turn carries whose bytes the
  /// model cannot be given.
  public static let attachmentUnreadableSection = "attachment.unreadable"

  /// Markdown heading used for conversation compaction.
  public static let contextSummarySection = "context-summary"

  private let sections: [String: String]

  /// Parses a Markdown prompt document into uniquely named sections.
  ///
  /// - Parameters:
  ///   - markdown: The complete Markdown source owned by the harness.
  ///   - heading: What starts a section's heading line: `## ` by default, or
  ///     `# ` for a document whose prompts hold level-two headings.
  /// - Throws: `AgentHarnessError.missingPromptSection` for an empty document.
  public init(markdown: String, heading: String = "## ") throws {
    var parsed: [String: String] = [:]
    var activeName: String?
    var activeLines: [String] = []

    func saveActive() throws {
      guard let activeName else { return }
      guard parsed[activeName] == nil else {
        throw AgentHarnessError.missingPromptSection(activeName)
      }
      parsed[activeName] = activeLines.joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    for line in markdown.components(separatedBy: .newlines) {
      if line.hasPrefix(heading) {
        try saveActive()
        let name = String(line.dropFirst(heading.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { continue }
        activeName = name
        activeLines = []
      } else if activeName != nil {
        activeLines.append(line)
      }
    }
    try saveActive()
    guard !parsed.isEmpty else {
      throw AgentHarnessError.missingPromptSection("document")
    }
    self.sections = parsed
  }

  /// Reads `AgentPrompts.md`, which is built into the program.
  public static func loadBundled() throws -> AgentPromptLibrary {
    try embedded(PackageResources.AgentPrompts_md)
  }

  /// Reads the memory librarian's prompts, `MemoryPrompts.md`, whose
  /// sections start at level-one headings.
  public static func loadMemoryPrompts() throws -> AgentPromptLibrary {
    try embedded(PackageResources.MemoryPrompts_md, heading: "# ")
  }

  /// The code review sessions' prompts (docs/REVIEW.md, The pipeline).
  public static func loadReviewPrompts() throws -> AgentPromptLibrary {
    try embedded(PackageResources.ReviewPrompts_md)
  }

  private static func embedded(_ markdown: [UInt8], heading: String = "## ") throws -> AgentPromptLibrary {
    try AgentPromptLibrary(markdown: String(decoding: markdown, as: UTF8.self), heading: heading)
  }

  /// Returns a prompt section after replacing its runtime placeholders.
  ///
  /// - Parameters:
  ///   - name: The exact Markdown heading without the `## ` prefix.
  ///   - values: Runtime text values keyed by placeholder name.
  /// - Returns: The rendered prompt section.
  /// - Throws: A missing-section or unresolved-placeholder error.
  public func render(section name: String, values: [String: String] = [:]) throws -> String {
    guard var result = sections[name] else { throw AgentHarnessError.missingPromptSection(name) }
    // Every marker must have a value. The check reads the section itself, so
    // a value that contains `{{…}}`, such as code in a memory, is not a marker.
    var rest = result[...]
    while let marker = rest.range(of: #"\{\{[^{}]+\}\}"#, options: .regularExpression) {
      let key = String(rest[marker].dropFirst(2).dropLast(2))
      guard values[key] != nil else { throw AgentHarnessError.unresolvedPromptValue(String(rest[marker])) }
      rest = rest[marker.upperBound...]
    }
    for key in values.keys.sorted() {
      result = result.replacingOccurrences(of: "{{\(key)}}", with: values[key]!)
    }
    return result
  }

  /// Loads the Markdown section that describes one model-facing tool.
  ///
  /// Tool headings use the form `## tool.<registered-name>`; all descriptive
  /// language comes from that Markdown body rather than a Swift string literal.
  public func toolDescription(named name: String) throws -> String {
    let section = "tool.\(name)"
    guard let description = sections[section], !description.isEmpty else {
      throw AgentHarnessError.missingToolDescription(name)
    }
    return description
  }
}
