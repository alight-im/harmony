import Foundation
import HSRToolList
import HarmonyCore
import KwiftDB
import Logging
import ModelBoard

/// One claimed reply, run to its end.
struct ReplyRun: Sendable {
  let start: ReplyStart
  let server: SyncServer
  let database: Database
  let harness: AgentHarness
  let configuration: WorkerConfiguration

  /// Streams the reply into the database while renewing its lease, then
  /// settles it. When `stopped` finishes, the stream ends at once and the
  /// reply settles as cancelled with what it had written; cancelling the
  /// calling task does the same.
  func run(until stopped: AsyncStream<Void>? = nil) async -> ConversationTitler.Job? {
    await withDiscardingTaskGroup { group in
      group.addTask { await renewLease() }
      defer { group.cancelAll() }
      return await answer(until: stopped)
    }
  }

  /// Renews the lease every ``WorkerConfiguration/renewalInterval`` until cancelled.
  private func renewLease() async {
    while true {
      do { try await Task.sleep(for: configuration.renewalInterval) } catch { return }
      do { try await ReplySteps.renew(start, at: configuration.now(), on: server) } catch {
        // A missed renewal is retried at the next interval; past the lease's
        // expiry another instance may take the reply over.
        configuration.logger.error("reply lease renewal failed", metadata: ["reply": "\(start.reply)", "error": "\(error)"])
      }
    }
  }

  /// Streams the reply until it ends or `stopped` finishes, then settles
  /// it. Returns the conversation to name when this was its first completed
  /// reply.
  ///
  /// Only the stream is cancelled by a stop. Settling runs here, outside it,
  /// so the partial text and the cancelled state are written even though the
  /// stream was cut off.
  private func answer(until stopped: AsyncStream<Void>?) async -> ConversationTitler.Job? {
    let outcome = await withTaskGroup(of: ReplyOutcome?.self) { group in
      group.addTask { await produce() }
      if let stopped {
        // Finishing the signal's stream ends this loop.
        group.addTask {
          for await _ in stopped {}
          return nil
        }
      }
      while let next = await group.next() {
        // The stream ended, or the stop fired and the stream is told to end.
        group.cancelAll()
        if let next { return next }
      }
      return ReplyOutcome(ending: .cancelled, writer: ReplyStreamWriter(start: start, server: server, now: configuration.now))
    }
    var writer = outcome.writer
    do { try await writer.flush() } catch {
      configuration.logger.error("reply text flush failed", metadata: ["reply": "\(start.reply)", "error": "\(error)"])
    }
    do { try await ReplySteps.finish(start, as: outcome.ending, at: configuration.now(), on: server) } catch {
      // The reply stays running until its lease expires and recovery
      // settles it.
      configuration.logger.error("reply finish failed", metadata: ["reply": "\(start.reply)", "error": "\(error)"])
    }
    if let mining = outcome.mining { configuration.librarian?.enqueue(mining) }
    guard case .completed = outcome.ending else { return nil }
    return outcome.naming
  }

  /// Builds the prompt and streams the model's answer into the database.
  /// Returns how the stream ended and what is left to settle; cancellation
  /// ends it as cancelled.
  private func produce() async -> ReplyOutcome {
    let outcome = await produceReply()
    await reportToParent(outcome.ending)
    return outcome
  }

  /// A sub-agent's ended reply reaches the conversation that started it
  /// (docs/DATA.md, Sub-agents, Reporting); any other reply reports nothing.
  private func reportToParent(_ ending: ReplyEnding) async {
    let key = start.conversationKey
    let server = server
    let configuration = configuration
    let database = database
    // A stopped reply still reports: the report does not run under its
    // cancellation.
    await Task {
      do {
        guard let conversation = try await WorkerReads.read(database, { rows in try await rows.find(key) }),
          let parent = conversation.parent
        else { return }
        let agent = String(conversation.conversation.prefix(8))
        let who = "Sub-agent `\(agent)` (\(conversation.title))"
        let text: String
        var failed = false
        switch ending {
        case .completed(let answer, _, _, _):
          text = "\(who) finished:\n\(TunnelCallRecord.clipped(answer ?? ""))"
        case .failed(let reason):
          text = "\(who) failed: \(reason)"
          failed = true
        case .cancelled:
          text = "\(who) was stopped."
        }
        _ = try await server.call(.agentReport, SubagentReport(
          owner: conversation.owner, parent: parent, agent: agent, text: text, failed: failed,
          event: "report-\(start.reply)", at: configuration.now()), answer: Bool.self)
      } catch {
        configuration.logger.error(
          "reporting a sub-agent to its parent failed", metadata: ["conversation": "\(key)", "error": "\(error)"])
      }
    }.value
  }

  private func produceReply() async -> ReplyOutcome {
    var writer = ReplyStreamWriter(start: start, server: server, now: configuration.now)
    let claimed = configuration.now()
    do {
      let key = start.conversationKey
      var conversation = try await WorkerReads.read(database) { rows in try await rows.find(key) }
      // Refused before any model call when Harmony serves it and the plan is
      // spent (docs/DATA.md, Accounts).
      let accounting = try await ReplyAccounting.prepare(
        owner: start.command.owner, route: start.command.modelRoute ?? conversation?.modelRoute,
        harmonyServes: configuration.harmonyServes, database: database, now: configuration.now())
      var prepared = try await prepare(for: conversation)
      var run = try await stream(
        prepared.profile, userText: start.userText, events: start.events ?? [], continuing: start.base,
        attachments: start.attachments, into: &writer, claimed: claimed)
      var pins = [prepared.pin].compactMap { $0 }
      if run.handedOff {
        // The chat switched to Work (docs/DATA.md, Chats that switch to
        // Work): the same transcript goes on as a Work reply, in the same
        // message.
        conversation = try await WorkerReads.read(database) { rows in try await rows.find(key) }
        writer.continueAfterHandoff()
        prepared = try await prepare(for: conversation)
        if let pin = prepared.pin { pins.append(pin) }
        let note = try harness.prompt(section: AgentPromptLibrary.workSwitchContinueSection)
        run = try await stream(
          prepared.profile, userText: note, continuing: nil, attachments: [], into: &writer, claimed: claimed)
      }
      let profile = prepared.profile
      let answer = run.answer
      let fallback = run.fallbackIndex.map { profile.fallbackModels[$0] }
      let answered = fallback ?? profile.model
      let route = fallback?.remoteIDs.first.map { ModelRoute(provider: $0.service.rawValue, model: $0.id) }
        ?? start.command.modelRoute ?? conversation?.modelRoute
      let charge = await accounting.charge(for: writer.rounds, prices: configuration.prices)
      var outcome = ReplyOutcome(
        ending: .completed(text: answer, usage: writer.usage, model: route, charge: charge),
        writer: writer)
      // Every request reads or writes the cache, so its lifetime starts over.
      for pin in pins {
        do { try await PromptCachePins.touch(pin, model: profile.model, on: server, at: configuration.now()) } catch {
          // The answer is complete; only the cache pin's lifetime is not
          // extended.
          configuration.logger.error("prompt cache pin touch failed", metadata: ["error": "\(error)"])
        }
      }
      if let conversation, conversation.botID == nil, let answer, !answer.isEmpty {
        let asked: [String]
        do { asked = try await userMessages(of: conversation) } catch {
          configuration.logger.error(
            "reading the branch's user messages failed; titling from this message alone",
            metadata: ["conversation": "\(conversation.conversation)", "error": "\(error)"])
          asked = [start.userText]
        }
        if ConversationTitleSchedule.mayRetitle(conversation, userMessages: asked.count),
          let timing = ConversationTitleSchedule.timing(userMessages: asked.count, kind: conversation.kind)
        {
          outcome.naming = ConversationTitler.Job(
            owner: conversation.owner, conversation: conversation.conversation, replacing: conversation.title,
            user: asked.joined(separator: "\n\n"), answer: answer, replyModel: answered,
            reply: start.reply, timing: timing)
        }
        // A reply started by events has no exchange with the person to learn from.
        if configuration.librarian != nil, conversation.temporary == nil, start.events == nil {
          outcome.mining = .mine(
            owner: conversation.owner, conversation: conversation.conversation,
            exchange: "User: \(start.userText)\n\nAssistant: \(answer)", work: conversation.kind == .work)
        }
      }
      return outcome
    } catch is CancellationError {
      return ReplyOutcome(ending: .cancelled, writer: writer)
    } catch {
      if Task.isCancelled { return ReplyOutcome(ending: .cancelled, writer: writer) }
      configuration.logger.error(
        "reply failed",
        metadata: ["reply": "\(start.reply)", "model": "\(start.command.modelRoute.map { "\($0.provider)/\($0.model)" } ?? "default")", "error": "\(error)"])
      return ReplyOutcome(ending: .failed(Self.describe(error)), writer: writer)
    }
  }

  /// A reply's prompt, tools and memory, and the prompt-cache pin it
  /// holds, for `conversation` as it is now.
  private struct PreparedReply {
    var profile: AgentProfile
    var pin: PromptCacheRecord?
  }

  /// Builds the reply's profile for `conversation`: its prompt, tools and
  /// memory. A chat's profile offers `switch_to_work` and hands off once it
  /// is called (docs/DATA.md, Chats that switch to Work).
  private func prepare(for conversation: ConversationRecord?) async throws -> PreparedReply {
    var profile = try await configuration.profile(start.command, conversation)
    // The voice everything is written in (docs/DATA.md, Personality).
    let preferences: PreferencesRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(PreferencesRecord.Key(owner: start.command.owner))
    }
    profile.promptSection = (preferences?.personality ?? .standard).promptSection
    if conversation?.kind == .work { profile.maximumToolRounds = nil }
    profile.projectDescription = try await projectDescription(of: conversation)
    // one million tokens before the history compacts; the background model
    // summarizes it.
    profile.contextPolicy = .forModel(profile.model.identity)
    profile.contextPolicy.summaryModels = await summaryModels(owner: start.command.owner)
    profile.fallbackModels = await replyFallbackModels(
      owner: start.command.owner, replying: start.command.modelRoute ?? conversation?.modelRoute)
    // Sub-agents (docs/DATA.md, Sub-agents): their prompt, and the
    // messages steering any reply between its steps.
    profile.isSubagent = conversation?.parent != nil
    let steeringTake = ConversationSteeringTake(owner: start.command.owner, conversation: start.command.conversation)
    let server = server
    profile.steering = { try await server.call(.steeringTake, steeringTake, answer: [ConversationEvent].self) }
    let database = database
    let key = start.conversationKey
    profile.interruption = {
      SubagentWorkerMutations.interrupting(try await WorkerReads.read(database) { rows in try await rows.find(key) })
    }
    if let web = configuration.web {
      profile.tools += web.tools(model: start.command.modelRoute?.model ?? "")
    }
    if let conversation, ModelListTool.offered(to: conversation) {
      profile.tools.append(ModelListTool(owner: conversation.owner, database: database).tool)
    }
    if let conversation, conversation.botID == BotRecord.chatID {
      profile.tools.append(Delegation.tool(start: start, server: server, now: configuration.now))
    }
    if let conversation, WorkSwitchTool.offered(to: conversation) {
      let workSwitch = WorkSwitchTool(
        owner: conversation.owner, conversation: conversation.conversation, reply: start.reply,
        database: database, server: server, logger: configuration.logger, now: configuration.now)
      profile.tools.append(workSwitch.tool)
      let handoff = workSwitch.handoff
      profile.handoff = { await handoff.isRequested }
    }
    // A stale conversation row never outlives the plan's machine access
    // (docs/BASH_MODE.md).
    let bashMode: Bool
    if conversation?.bashMode == true {
      bashMode = try await WorkerReads.read(database) { rows in
        let account = try await rows.find(AccountRecord.Key(owner: start.command.owner))
        let plans = try await rows.all(PlanRecord.self, where: [])
        return AccountStanding(account: account, custom: plans).allows(.hostMachine)
      }
    } else {
      bashMode = false
    }
    let tunnel = try await TunnelTools.make(
      for: conversation, database: database, server: server, now: configuration.now)
    if let tunnel {
      profile.tools += tunnel.tools
      let owner = start.command.owner
      // The computer has exactly the account's enabled Apps (PLUGIN_ARCHITECTURE.md,
      // Every device holds only its installed Apps): the model is told about theirs only.
      let loadedNames = conversation?.loadedTools ?? []
      let (devices, folders, apps, grouped) = try await WorkerReads.read(database) { rows in
        let enabled = try await rows.all(AppRecord.self, where: [.equals("owner", owner)]).filter(\.enabled)
        var versions: [AppVersionRecord] = []
        for app in enabled.sorted(by: { $0.app < $1.app }) {
          let key = AppVersionRecord.Key(owner: owner, app: app.app, version: app.current)
          if let version = try await rows.find(key) { versions.append(version) }
        }
        return (
          try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)]),
          try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)]),
          versions.map(\.details),
          try await Self.groupedFunctions(loadedNames, of: versions, rows: rows)
        )
      }
      profile.work = try Self.workTools(
        loaded: loadedNames, apps: apps, grouped: grouped,
        editsWithV4A: profile.model.identity.family == .gpt,
        machines: Self.machineLines(
          devices: devices, folders: folders, folder: conversation?.folder, at: configuration.now(), apps: apps),
        missingTools: Self.missingTools(on: devices))
    }
    if bashMode {
      // Commands run on the conversation's computer, never here
      // (docs/BASH_MODE.md).
      profile.tools.append(BashTools.bash(on: tunnel))
      profile.bashMode = true
    }
    // A Work conversation's prefix holds Work memory (docs/DATA.md, Work
    // memory), and its tunnel tools when it has a computer.
    let isWork = conversation?.kind == .work
    let cacheScope = PromptCachePins.Scope.make(work: isWork, computer: tunnel != nil, bash: bashMode)
    profile.cacheKey = PromptCachePins.cacheKey(profile.cacheKey, scope: cacheScope)
    // Context export (docs/DATA.md): read once here, as the reply starts.
    profile.requestObserver = await ContextExport.attach(
      owner: start.command.owner, conversation: start.command.conversation,
      exports: configuration.exportsDirectory, database: database,
      logger: configuration.logger, now: configuration.now)
    var pin: PromptCacheRecord?
    // The person's pages, as XML (docs/PAGES.md, Operations).
    if let conversation, conversation.botID == nil {
      profile.tools += PageTools(owner: conversation.owner, database: database, server: server, now: configuration.now).tools
    }
    // A temporary conversation never changes memory; an unpersonalized one
    // does not see it either.
    if let conversation, conversation.temporary != .unpersonalized {
      let saved = conversation.temporary == nil && conversation.botID == nil
      let memory = MemoryTools(
        owner: conversation.owner, database: database, server: saved ? server : nil,
        librarian: saved ? configuration.librarian : nil,
        conversation: conversation.conversation, work: isWork && conversation.botID == nil, now: configuration.now)
      profile.tools += memory.tools
      if saved {
        pin = try await PromptCachePins.pin(
          memory, into: &profile, harness: harness, on: server, database: database, at: configuration.now(),
          scope: cacheScope)
      } else {
        // Off the pin: a temporary run's smaller tool set must not become
        // the prefix every other conversation is fitted to.
        let current = try await memory.memory()
        profile.memory = current.isEmpty ? nil : current
      }
    }
    if let bot = conversation?.botID {
      let key = BotRecord.Key(owner: start.command.owner, bot: bot)
      guard let definition = try await WorkerReads.read(database, { try await $0.find(key) }) else {
        throw FunctionFailure.refused("the Bot no longer exists")
      }
      let section = definition.kind == .chat ? "agent.chat-bot" : "agent.task-bot"
      let purpose = try harness.prompt(section: section)
      let base = try harness.instructions(section: profile.promptSection, memory: profile.memory)
      profile.instructions = base + "\n\n" + purpose
      profile.projectDescription = [definition.name, definition.instructions].filter { !$0.isEmpty }.joined(separator: "\n")
    }
    return PreparedReply(profile: profile, pin: pin)
  }

  /// The HSR base runtime's plugin name, whose functions every Work reply has.
  static let basePlugin = "HSR"

  /// The most functions the prompt names for one App.
  static let coreToolLimit = 10

  /// The most groups of one App the prompt lists with their summaries; an
  /// App with more has only their names listed, so the prompt stays small
  /// whatever is installed.
  static let describedGroupLimit = 20

  /// What a Work reply's prompt says about the HSR functions
  /// (PLUGIN_ARCHITECTURE.md, Tool discovery): for each of `apps` (the
  /// account's enabled Apps, which its computers have) its line, its core
  /// tools and its groups; the loaded functions with their headers (a
  /// loaded group's without descriptions) and their Apps' skills; and the
  /// machines `on:` reaches. The base runtime's functions are always loaded.
  ///
  /// - Throws: When the base runtime's skill cannot be read.
  ///   - editsWithV4A: Whether the model edits files with `ApplyPatchV4A`
  ///     (GPT-family) rather than `StringReplace`: each sees only its own.
  ///   - grouped: The functions of loaded names a grouped App's details do
  ///     not list (a group, or one of a group's functions), by name, from
  ///     `app_functions` (``groupedFunctions(_:of:rows:)``).
  static func workTools(
    loaded names: [String], apps: [AppDetails], grouped: [String: [AppDetails.Function]] = [:],
    editsWithV4A: Bool = false, machines: [String] = [], missingTools: [String: [String]] = [:]
  ) throws -> AgentWorkTools {
    let base = try HSRToolList.plugins()
    let otherEditing = editsWithV4A ? ["StringReplace.", "StringReplaceBatch."] : ["ApplyPatchV4A."]
    let baseTools = HSRToolList.all.filter { tool in
      tool.plugin == Self.basePlugin && !otherEditing.contains { tool.name.hasPrefix($0) }
    }
    let scripted = apps.filter { $0.module != nil && $0.module != Self.basePlugin }
    let coreBase = apps.first { $0.module == Self.basePlugin }?.coreTools

    var named = Self.core(baseTools.map(\.name), coreBase)
    var plugins = base.map(\.summary)
    for app in scripted {
      let ungrouped = app.functions.filter { $0.group == nil }.map(\.name)
      named += Self.core(ungrouped, app.coreTools)
      let (summary, _) = Self.split(app.skill)
      var line = "`\(app.module ?? "")` (\(app.name)): \(summary ?? app.summary)"
      let groups = app.groups ?? []
      if groups.count > Self.describedGroupLimit {
        line += " Groups, loaded by name (`HSR.loadTools([\"\(groups[0].name)\"])`), each its own module: "
        line += groups.map { $0.name.split(separator: ".").last.map(String.init) ?? $0.name }.joined(separator: ", ") + "."
      } else if !groups.isEmpty {
        line += " Groups, loaded by name: " + groups.map { "`\($0.name)` (\($0.summary))" }.joined(separator: "; ") + "."
      }
      for tool in app.hostTools ?? [] {
        guard let machines = missingTools[tool], !machines.isEmpty else { continue }
        line += " Needs `\(tool)` on the computer, missing on \(machines.joined(separator: ", ")): its calls fail there until it is installed."
      }
      plugins.append(line)
    }

    var loaded = baseTools.map { "`\($0.name)`: `\($0.header)`\n\($0.description)" }
    var skills = base.filter { $0.name == Self.basePlugin }.map(\.skill)
    var loadedApps: Set<String> = []
    for name in names {
      for app in scripted {
        if let group = app.groups?.first(where: { $0.name == name }) {
          let headers = (grouped[name] ?? []).map { "`\($0.name)`: `\($0.header)`" }
          loaded.append("Group `\(group.name)` (`import \(group.module)`; `HSR.describeTool` gives a function's description):\n" + headers.joined(separator: "\n"))
          loadedApps.insert(app.name)
        } else if let function = app.functions.first(where: { $0.name == name })
          ?? grouped[name]?.first.flatMap({ found in app.groups?.contains { $0.name == found.group } == true ? found : nil })
        {
          loaded.append("`\(function.name)`: `\(function.header)`\n\(function.description)")
          loadedApps.insert(app.name)
        }
      }
    }
    for app in scripted where loadedApps.contains(app.name) {
      if let skill = Self.split(app.skill).skill, !skill.isEmpty { skills.append(skill) }
    }
    return AgentWorkTools(
      names: named, plugins: plugins, loaded: loaded, skills: skills, machines: machines, editsWithV4A: editsWithV4A)
  }

  /// The functions of the `loaded` names that grouped Apps' details do not
  /// list, by name: a group's every function, or one function of a group,
  /// read from `app_functions` for the account's version of its App.
  static func groupedFunctions(
    _ loaded: [String], of versions: [AppVersionRecord], rows: HarmonyRows
  ) async throws -> [String: [AppDetails.Function]] {
    var found: [String: [AppDetails.Function]] = [:]
    for name in loaded {
      for version in versions {
        let groups = version.details.groups ?? []
        guard !groups.isEmpty, !version.details.functions.contains(where: { $0.name == name }) else { continue }
        var named: [Condition] = [.equals("app", version.app), .equals("version", version.version)]
        if groups.contains(where: { $0.name == name }) {
          named.append(.equals("group", name))
        } else if let namespace = name.split(separator: ".").first,
          groups.contains(where: { $0.name.hasSuffix(".\(namespace)") })
        {
          named.append(.equals("function", name))
        } else {
          continue
        }
        let matches = try await rows.all(AppFunctionRecord.self, where: named).sorted { $0.order < $1.order }
        if !matches.isEmpty { found[name] = matches.map(\.details) }
      }
    }
    return found
  }

  /// An App's core tools among `functions`: the ones it names, else its
  /// first ``coreToolLimit``.
  private static func core(_ functions: [String], _ coreTools: [String]?) -> [String] {
    guard let coreTools else { return Array(functions.prefix(coreToolLimit)) }
    return Array(coreTools.filter(functions.contains).prefix(coreToolLimit))
  }

  /// A skill's first paragraph (the App's line in the prompt) and the rest.
  private static func split(_ skill: String?) -> (summary: String?, skill: String?) {
    guard let text = skill?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return (nil, nil) }
    let parts = text.components(separatedBy: "\n\n")
    return (parts.first, parts.dropFirst().joined(separator: "\n\n"))
  }

  /// One line per machine of the owner for the Work prompt: its id, name,
  /// platform, whether it is online, and the conversation's Work folder on
  /// it (PLUGIN_ARCHITECTURE.md, Calls on another machine).
  static func machineLines(
    devices: [TunnelDeviceRecord], folders: [WorkFolderRecord], folder: String?, at now: Int64,
    apps: [AppDetails] = []
  ) -> [String] {
    // In the order people read names (iMac before Server), not by code
    // point, where every capital sorts first.
    devices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map { device in
      let state = device.isOnline(at: now) ? "online" : "offline"
      let here = folders.contains { $0.device == device.device && $0.path == folder }
      let work = here ? ", Work folder `\(folder ?? "")`" : ", no Work folder of this conversation"
      var line = "`\(device.machine)`: \(device.name) (\(device.platform.rawValue), \(state)\(work))"
      let missing = (device.missingTools ?? []).map { tool in
        let needing = apps.filter { $0.hostTools?.contains(tool) == true }.map(\.name)
        return needing.isEmpty ? "`\(tool)`" : "`\(tool)` (\(needing.joined(separator: ", ")))"
      }
      if !missing.isEmpty { line += "; missing host tools: " + missing.joined(separator: ", ") }
      return line
    }
  }

  /// Each host tool a computer reported missing, with the computers lacking
  /// it as the prompt names them (PLUGIN_ARCHITECTURE.md, Required host
  /// tools).
  static func missingTools(on devices: [TunnelDeviceRecord]) -> [String: [String]] {
    var missing: [String: [String]] = [:]
    for device in devices.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
      for tool in device.missingTools ?? [] {
        missing[tool, default: []].append("\(device.name) (`\(device.machine)`)")
      }
    }
    return missing
  }

  /// The models a reply moves to, in order, when its own model fails: the
  /// owner's fallback model, then the background model, skipping the one the
  /// reply already runs on and any route that does not resolve.
  private func replyFallbackModels(owner: String, replying route: ModelRoute?) async -> [ModelBoard.Model] {
    guard let resolve = configuration.resolveModel else { return [] }
    let key = PreferencesRecord.Key(owner: owner)
    let preferences: PreferencesRecord?
    do { preferences = try await WorkerReads.read(database) { rows in try await rows.find(key) } } catch {
      configuration.logger.error(
        "reading the fallback model failed; the reply has none",
        metadata: ["owner": "\(owner)", "error": "\(error)"])
      return []
    }
    var models: [ModelBoard.Model] = []
    var seen: [ModelRoute] = route.map { [$0] } ?? []
    for fallback in [preferences?.fallbackModel, preferences?.backgroundModel].compactMap({ $0 }) where !seen.contains(fallback) {
      seen.append(fallback)
      do { models.append(try resolve(fallback)) } catch {
        configuration.logger.notice(
          "fallback model unavailable; skipping it", metadata: ["route": "\(fallback)", "error": "\(error)"])
      }
    }
    return models
  }

  /// The models that summarize a long history, in the order to try them:
  /// the background model in the owner's settings (`backgroundModel`), then
  /// the fallback model (`fallbackModel`), skipping one that does not
  /// resolve. The harness tries the reply's own model after them.
  private func summaryModels(owner: String) async -> [ModelBoard.Model] {
    guard let resolve = configuration.resolveModel else { return [] }
    let key = PreferencesRecord.Key(owner: owner)
    let preferences: PreferencesRecord?
    do { preferences = try await WorkerReads.read(database) { rows in try await rows.find(key) } } catch {
      configuration.logger.error(
        "reading the background model failed; summarizing with the reply's model",
        metadata: ["owner": "\(owner)", "error": "\(error)"])
      return []
    }
    var models: [ModelBoard.Model] = []
    for route in [preferences?.backgroundModel, preferences?.fallbackModel].compactMap({ $0 }) {
      do { models.append(try resolve(route)) } catch {
        configuration.logger.notice(
          "background model unavailable; trying the next", metadata: ["route": "\(route)", "error": "\(error)"])
      }
    }
    return models
  }

  /// The texts of the user messages on this reply's branch, oldest first.
  private func userMessages(of conversation: ConversationRecord) async throws -> [String] {
    let messages = try await WorkerReads.read(database) { rows in
      try await rows.all(MessageRecord.self, where: [
        .equals("owner", conversation.owner),
        .equals("conversation", conversation.conversation),
      ])
    }
    let byID = Dictionary(messages.map { ($0.message, $0) }, uniquingKeysWith: { first, _ in first })
    var texts: [String] = []
    var next: String? = start.reply
    while let id = next, let message = byID[id] {
      if message.role == .user { texts.append(message.text) }
      next = message.parent
    }
    return texts.reversed()
  }

  /// The description of the project `conversation` belongs to, or nil.
  private func projectDescription(of conversation: ConversationRecord?) async throws -> String? {
    guard let conversation, let project = conversation.project else { return nil }
    let key = ProjectRecord.Key(owner: conversation.owner, project: project)
    return try await WorkerReads.read(database) { rows in try await rows.find(key) }?.description
  }

  /// Runs the harness and writes its events, flushing gathered text every
  /// flush interval. Returns how the run ended.
  ///
  /// - Throws: `CancellationError` when the run was cancelled, or what the
  ///   harness or the database throws.
  private func stream(
    _ profile: AgentProfile, userText: String, events turnEvents: [ConversationEvent] = [], continuing base: String?,
    attachments records: [AttachmentRecord], into writer: inout ReplyStreamWriter, claimed: Int64
  ) async throws -> StreamedRun {
    let attachments = await AttachmentLoader(store: configuration.files, logger: configuration.logger)
      .load(records)
    // The run's requests are counted for its reply (docs/USAGE.md); the
    // harness's run task keeps the attribution it starts with.
    let usage = ModelUsageAttribution(
      purpose: profile.isSubagent ? .subagent : profile.work == nil ? .reply : .work, reply: start.reply)
    let events = ModelUsageAttribution.$current.withValue(usage) {
      harness.run(
        sessionID: start.reply, continuing: base, userText: userText, events: turnEvents, attachments: attachments,
        profile: profile)
    }
    let interval = configuration.flushInterval
    var answer: String?
    var fallbackIndex: Int?
    var handedOff = false
    let began = configuration.now()
    var requested: Int64?
    var firstOutput: Int64?
    try await withThrowingTaskGroup(of: Void.self) { group in
      let (inputs, feed) = AsyncThrowingStream.makeStream(of: ReplyInput.self, throwing: (any Error).self)
      group.addTask {
        do {
          for try await event in events { feed.yield(.event(event)) }
          feed.finish()
        } catch {
          feed.finish(throwing: error)
        }
      }
      group.addTask {
        while true {
          do { try await Task.sleep(for: interval) } catch { return }
          feed.yield(.flush)
        }
      }
      defer { group.cancelAll() }
      for try await input in inputs {
        switch input {
        case .event(let event):
          if requested == nil, case .generationStarted = event { requested = configuration.now() }
          if firstOutput == nil, event.isOutput {
            let at = configuration.now()
            firstOutput = at
            // Where the wait before the first word goes: the queue (send to
            // claim), the prompt (memory, cache pin), the harness (history,
            // summary) and the model (request to first output).
            configuration.logger.info("reply first output", metadata: [
              "reply": "\(start.reply)",
              "model": "\(start.command.modelRoute.map { "\($0.provider)/\($0.model)" } ?? "-")",
              "queue_ms": "\(claimed - start.command.created)",
              "prompt_ms": "\(began - claimed)",
              "harness_ms": "\((requested ?? at) - began)",
              "model_ms": "\(at - (requested ?? began))",
              "total_ms": "\(at - start.command.created)",
            ])
          }
          try await writer.record(event)
          if case .completed(let result) = event {
            answer = result.text
            fallbackIndex = result.fallbackIndex
            handedOff = result.handedOff
          }
        case .flush:
          try await writer.flush()
        }
      }
      // Cancelling ends the loop quietly; the reply is still not complete.
      try Task.checkCancellation()
      try await writer.flush()
    }
    return StreamedRun(answer: answer, fallbackIndex: fallbackIndex, handedOff: handedOff)
  }

  /// How one harness run of the reply ended: the model's final answer, and
  /// whether it handed the reply off instead (``AgentRunResult/handedOff``).
  private struct StreamedRun {
    var answer: String?
    var fallbackIndex: Int?
    var handedOff: Bool
  }

  static func describe(_ error: any Error) -> String {
    (error as? any LocalizedError)?.errorDescription ?? String(describing: error)
  }
}


/// What a reply's run reacts to: the harness's next event, or the time to
/// write what has gathered.
private enum ReplyInput: Sendable {
  case event(AgentEvent)
  case flush
}
