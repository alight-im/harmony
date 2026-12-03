import AI
import AIAnthropic
import HarmonyCore
import HarmonyWorker
import Kten
import KwiftDB
import ModelBoard

/// The database, the scripted provider and the agent harness a worker test
/// runs against, plus factories for the workers and chats that use them.
struct WorkerRig: Sendable {
  static let model = ModelBoard.Model(
    identity: ModelIdentity(provider: .anthropic, family: .claude, variant: .fable, version: "5.6"),
    capabilities: ModelCapabilities(streaming: true, toolCalling: true, reasoning: true),
    remoteIDs: [RemoteModelID(service: .anthropic, protocol: .anthropic, region: .global, id: "claude-test")]
  )

  let harness: SyncHarness
  let provider: ScriptedProvider
  let agent: AgentHarness

  /// Builds a rig whose provider answers `responses`, with `tools` registered.
  init(responses: [ScriptedResponse], tools: [any AnyAgentTool] = []) async throws {
    harness = try await SyncHarness()
    provider = ScriptedProvider(responses)
    agent = try Self.agent(provider: provider, server: harness.server, database: harness.database, tools: tools)
  }

  /// An agent harness that answers through `provider` and keeps its
  /// transcripts through `server`.
  static func agent(
    provider: ScriptedProvider, server: SyncServer, database: Database, tools: [any AnyAgentTool] = [],
    base: String = "You are a test assistant."
  ) throws -> AgentHarness {
    let gateway = Gateway(
      backends: [AnthropicBackend(apiKey: "test")],
      transport: provider,
      resilience: Resilience(retry: .none, timeout: .none)
    )
    let descriptions = tools.map { "## tool.\($0.name)\nA test tool.\n" }.joined(separator: "\n")
    let prompts = try AgentPromptLibrary(
      markdown: "## agent\n\(base)\n\n{{memory}}\n\n"
        + "## agent.professional\nPROFESSIONAL \(base)\n\n{{memory}}\n\n"
        + "## agent.friendly\nFRIENDLY \(base)\n\n{{memory}}\n\n"
        + "## agent.enthusiastic\nENTHUSIASTIC \(base)\n\n{{memory}}\n\n"
        + "## agent.conversation\n{{project}}\n{{conversation_summary}}\n\n"
        + descriptions + memorySections)
    return AgentHarness(
      gateway: gateway,
      tools: try AgentToolRegistry(tools: tools, promptLibrary: prompts),
      sessionStore: WorkerSessionStore(server: server, database: database),
      promptLibrary: prompts,
      retryPolicy: AgentRetryPolicy(maximumAttempts: 2, initialDelaySeconds: 0)
    )
  }

  /// The sections a reply uses: the instructions' memory, the updates given
  /// with a turn, the tools every reply gets, and a Work reply's tunnel tools
  /// and Work instructions, so every tool the worker registers is described.
  static let memorySections = """
    ## tool-call.description
    WHAT THE CALL DOES

    ## agent.memory
    MEMORY {{profile}} PAGES {{pages}}

    ## agent.memory-update
    UPDATE {{changes}}

    ## agent.memory-update.profile
    PROFILE CHANGE {{detail}} {{changes}}

    ## agent.memory-update.pages
    PAGES CHANGED {{pages}}

    ## agent.memory-update.deleted-pages
    PAGES DELETED {{pages}}

    ## agent.memory-replace
    REPLACE {{profile}} PAGES {{pages}}

    ## agent.work-memory
    WORK MEMORY {{profile}} PAGES {{pages}}

    ## agent.work-memory-replace
    WORK REPLACE {{profile}} PAGES {{pages}}

    ## tool.read_main_profile
    Reads the main profile.

    ## agent.instructions-update
    NEW INSTRUCTIONS {{instructions}}

    ## tool.read_memory_page
    Reads a page.

    ## tool.update_memory_page
    Updates a page.

    ## tool.search_memories
    Searches memory.

    ## tool.list_models
    Lists models.

    ## tool.switch_to_work
    Switches to Work.

    ## tool.page_list
    Lists pages.

    ## tool.page_read
    Reads a page as XML.

    ## tool.page_create
    Creates a page from XML.

    ## tool.page_update
    Replaces a page from XML.

    ## tool.run_script
    Runs a Swift script on a test Work computer.

    ## tool.patch_and_run_script
    Validates and applies test Work text edits, then runs a Swift script.

    ## tool.run_monitor_script
    Runs a Swift script on a test Work computer as a monitor.

    ## tool.patch_and_run_monitor_script
    Validates and applies test Work text edits, then runs a monitor script.

    ## tool.wait_script
    Waits for a test Work background job.

    ## tool.stop_script
    Stops a test Work background job.

    ## agent.work
    WORK FUNCTIONS {{tools}} PLUGINS {{plugins}} {{editing}}

    ## agent.work-editing
    WORK EDITING

    ## agent.work-editing-v4a
    WORK EDITING V4A

    ## agent.machines
    MACHINES {{machines}}

    ## agent.loaded-tools
    LOADED {{tools}} SKILLS {{skills}}

    ## transcript.user
    User: {{content}}

    ## transcript.assistant
    Assistant: {{content}}

    ## transcript.tool
    Tool result {{identifier}}: {{content}}

    ## transcript.tool-call
    Tool call {{name}} with arguments {{arguments}}

    ## transcript.structured-output
    Structured output: {{content}}

    ## transcript.non-text-input
    [Non-text input omitted from summary]

    ## transcript.media-output
    [Media output omitted from summary]

    ## transcript.separator


    """

  /// A worker for `instance`. `takeoverDelay` is in milliseconds; the default
  /// is long enough that no member ever takes another's command.
  func worker(
    _ instance: String,
    members: [String],
    takeoverDelay: Int64 = 600_000,
    leaseExpiry: Int64 = 600_000,
    titler: ConversationTitler? = nil
  ) -> ReplyWorker {
    Self.worker(
      instance, server: harness.server, database: harness.database, agent: agent,
      members: { members }, takeoverDelay: takeoverDelay, leaseExpiry: leaseExpiry, titler: titler)
  }

  /// A titler that asks the rig's provider, as the reply's model.
  func titler() throws -> ConversationTitler {
    ConversationTitler(
      server: harness.server, database: harness.database, harness: agent,
      prompts: try AgentPromptLibrary(markdown: Self.titleSections),
      model: { _ in Self.model })
  }

  static let titleSections = """
    ## title
    Title it.

    ## title.prompt
    User: {{user}} Assistant: {{assistant}}

    """

  /// A worker on any server, with short timings.
  static func worker(
    _ instance: String,
    server: SyncServer,
    database: Database,
    agent: AgentHarness,
    members: @escaping @Sendable () async -> [String],
    takeoverDelay: Int64 = 600_000,
    leaseExpiry: Int64 = 600_000,
    titler: ConversationTitler? = nil
  ) -> ReplyWorker {
    ReplyWorker(
      server: server,
      database: database,
      harness: agent,
      configuration: WorkerConfiguration(
        instance: instance,
        liveMembers: members,
        profile: { _, _ in AgentProfile(model: model, maximumToolRounds: 4) },
        leaseRenewal: .milliseconds(50),
        leaseExpiry: leaseExpiry,
        takeoverDelay: takeoverDelay,
        flushInterval: .milliseconds(5),
        titler: titler
      )
    )
  }

  /// An app on a conversation, with its messages subscribed.
  func chat(_ conversation: String) async throws -> Chat {
    let chat = try await Chat(harness: harness, conversation: conversation)
    try await chat.open()
    return chat
  }
}

/// Runs `workers` as services for the duration of `body`, then cancels them.
///
/// - Throws: What `body` throws, or what a worker's `run()` throws.
func withWorkers<Result: Sendable>(
  _ workers: [ReplyWorker],
  _ body: () async throws -> Result
) async throws -> Result {
  try await withThrowingDiscardingTaskGroup(returning: Result.self) { group in
    for worker in workers { group.addTask { try await worker.run() } }
    defer { group.cancelAll() }
    return try await body()
  }
}

/// A tool that returns its `text` once its latch opens.
struct EchoInput: KtenSchemaProviding {
  var text: String
  static var ktenSchema: KtenSchema { .object(fields: [KtenField("text", schema: .string)]) }
}

struct EchoOutput: Codable, Sendable {
  var echoed: String
}

extension AgentTool where Input == EchoInput, Output == EchoOutput {
  /// A tool named `echo` that waits at `latch`, so a test sees it running.
  static func echo(waitingAt latch: Latch) -> AgentTool {
    AgentTool(name: "echo") { input in
      await latch.wait()
      return EchoOutput(echoed: input.text)
    }
  }
}
