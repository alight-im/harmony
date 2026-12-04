import Foundation
import HarmonyCore
import KwiftDB
import Logging

/// The tools a Work reply gets when its folder is on one of the person's
/// computers: each call goes to that computer's `harmony-tunnel` agent through
/// the `tunnel_calls` table (docs/DATA.md, Tunnel).
struct TunnelTools: Sendable {
  /// How often a waiting call reads its row again.
  static let pollInterval = Duration.milliseconds(150)
  /// How long past its own timeout a call may take before it is given up.
  static let grace: Int64 = 60
  static let offline = "The computer is offline. Open Harmony on it, or check that its tunnel is on."
  /// How long a queued call may wait for the computer to claim it. A live
  /// agent claims a call as soon as sync brings it; one still queued after
  /// this went to a computer whose tunnel only looked online (its last
  /// `seen` was recent, but its connection is gone), so it is cancelled and
  /// answered as ``offline`` instead of waiting out its whole timeout.
  static let claimWindow: Int64 = 15
  static let lateAnswer = "The computer did not answer in time."

  let owner: String
  let conversation: String
  let device: String
  /// The Work folder's path on the computer.
  let folder: String
  let database: Database
  let server: SyncServer
  var now: @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }

  /// The tools for `conversation` when it is Work and one of the person's
  /// Work folders on a computer has its folder's path; nil otherwise.
  static func make(
    for conversation: ConversationRecord?, database: Database, server: SyncServer,
    now: @escaping @Sendable () -> Int64
  ) async throws -> TunnelTools? {
    // A conversation's folder is the Work folder's path, on its own computer
    // (docs/DATA.md, Where a conversation works); Cloud has no tunnel.
    guard let conversation, conversation.kind == .work, let path = conversation.folder,
      let device = conversation.device
    else { return nil }
    let owner = conversation.owner
    let folders = try await WorkerReads.read(database) { rows in
      try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
    }
    guard let folder = folders.first(where: { $0.path == path && $0.device == device }) else { return nil }
    return TunnelTools(
      owner: conversation.owner, conversation: conversation.conversation, device: device, folder: folder.path,
      database: database, server: server, now: now)
  }

  var tools: [any AnyAgentTool] {
    let available: [any AnyAgentTool] = [
      AgentTool<TunnelScriptInput, String>(name: TunnelTool.runScript.rawValue) { input in
        try await run(TunnelCallInput(tool: .runScript, script: input.script, timeout: input.timeout))
      },
      AgentTool<TunnelPatchAndRunInput, String>(name: TunnelTool.patchAndRunScript.rawValue) { input in
        guard let previous = try await previousScript() else { return Self.noPreviousScript }
        let script: String
        do throws(PreviousScriptPatch.Failure) {
          script = try PreviousScriptPatch.apply(input.patches, to: previous)
        } catch {
          // The model reads why its edits did not apply, and patches again.
          return error.description
        }
        // The call keeps the patched script, so the next patch edits it.
        return try await run(TunnelCallInput(tool: .patchAndRunScript, script: script, timeout: input.timeout))
      },
      AgentTool<TunnelMonitorInput, String>(name: TunnelTool.runMonitorScript.rawValue) { input in
        try await monitor(TunnelCallInput(tool: .runMonitorScript, script: input.script, timeout: input.maxSeconds))
      },
      AgentTool<TunnelPatchAndRunMonitorInput, String>(name: TunnelTool.patchAndRunMonitorScript.rawValue) { input in
        guard let previous = try await previousScript(monitor: true) else { return Self.noPreviousMonitor }
        let script: String
        do throws(PreviousScriptPatch.Failure) {
          script = try PreviousScriptPatch.apply(input.patches, to: previous)
        } catch {
          return error.description
        }
        return try await monitor(TunnelCallInput(tool: .patchAndRunMonitorScript, script: script, timeout: input.maxSeconds))
      },
      AgentTool<TunnelJobWaitInput, String>(name: Self.waitScript) { input in
        try await wait(job: input.job, seconds: min(max(input.seconds ?? 15, 1), 120))
      },
      AgentTool<TunnelJobStopInput, String>(name: Self.stopScript) { input in
        try await stop(job: input.job)
      },
    ]
    return available
  }

  static let noPreviousScript =
    "This conversation has no recent script to patch. Run one with `run_script` first."
  static let noPreviousMonitor =
    "This conversation has no recent monitor script to patch. Run one with `run_monitor_script` first."

  /// The script of this conversation's latest script call (`run_script`, or
  /// a `patch_and_run_script`, which keeps its patched script), or with
  /// `monitor` its latest monitor's; nil when there is none, or it was
  /// pruned (a day after it ended).
  func previousScript(monitor: Bool = false) async throws -> String? {
    let owner = owner
    let conversation = conversation
    let calls = try await WorkerReads.read(database) { rows in
      try await rows.all(TunnelCallRecord.self, where: [.equals("owner", owner), .equals("conversation", conversation)])
    }
    let scripts: Set<String> = monitor
      ? [TunnelTool.runMonitorScript.rawValue, TunnelTool.patchAndRunMonitorScript.rawValue]
      : [TunnelTool.runScript.rawValue, TunnelTool.patchAndRunScript.rawValue]
    return calls.filter { scripts.contains($0.input.tool) && $0.input.script != nil }
      .max { $0.created < $1.created }?.input.script
  }

  /// The tools that follow background jobs (docs/DATA.md, Background jobs).
  static let waitScript = "wait_script"
  static let stopScript = "stop_script"
  /// How long a tool call waits before its call becomes a job.
  static let foreground: Duration = .seconds(30)
  /// How much live output a job's answer shows, its last characters.
  static let liveShown = 3_000

  /// Sends `input` to the computer and waits for its answer. A stopped reply
  /// cancels the call, so the computer stops it too.
  func run(_ input: TunnelCallInput) async throws -> String {
    guard let call = try await start(input) else { return Self.offline }
    let followed: Followed
    do {
      followed = try await follow(call, for: Self.foreground)
    } catch {
      await cancel(call)
      throw error
    }
    // Still running: a background job from here on (docs/DATA.md, Background jobs).
    let why: String
    switch followed {
    case .ended(let answer): return answer
    case .running: why = "Still running after 30 seconds, now in the background"
    case .interrupted: why = "The person sent a message, so this script goes on in the background"
    }
    let current = try await find(call)
    return """
      \(why) as job `\(Self.job(call))`. Output so far:
      \(Self.live(current?.output))

      Call `wait_script` with this job to wait for more output or its end, run other scripts meanwhile, \
      or `stop_script` to stop it.
      """
  }

  /// The longest a monitor may run, in seconds (docs/DATA.md, Monitor scripts).
  static let longestMonitor = TunnelCallInput.longestTimeout

  /// Starts `input` as a monitor and answers at once: its lines and its end
  /// reach the conversation as events (docs/DATA.md, Monitor scripts).
  func monitor(_ input: TunnelCallInput) async throws -> String {
    guard let seconds = input.timeout, seconds >= 1 else { return "Give `maxSeconds`: how long the monitor may run." }
    guard seconds <= Self.longestMonitor else {
      return "`maxSeconds` is at most \(Self.longestMonitor). Give the time the work needs, with a small margin."
    }
    guard let call = try await start(input) else { return Self.offline }
    return """
      Monitor started as job `\(Self.job(call))` (at most \(seconds) seconds). Each line it prints reaches you \
      as an event, and so does its end, with its final output or error. Go on with other work; \
      `stop_script` stops it.
      """
  }

  /// Adds `input` as a queued call for the computer when it is online, and
  /// answers the call's id; nil when the computer is offline.
  func start(_ input: TunnelCallInput) async throws -> String? {
    let deviceKey = TunnelDeviceRecord.Key(owner: owner, device: device)
    let at = now()
    guard let record = try await WorkerReads.read(database, { rows in try await rows.find(deviceKey) }),
          record.isOnline(at: at) else { return nil }
    let call = UUID().uuidString.lowercased()
    try await server.call(.tunnelCallStart, TunnelCallStart(record: TunnelCallRecord(
      owner: owner, call: call, device: device, conversation: conversation, input: input, folder: folder,
      created: at, updated: at)))
    return call
  }

  /// Where a call is after ``follow(_:for:)``.
  enum Followed {
    /// It ended: its answer.
    case ended(String)
    /// Still running when the wait was over.
    case running
    /// Still running when a message that goes in at once arrived
    /// (``AgentToolInterruption``, docs/DATA.md, Steering).
    case interrupted
  }

  /// Waits on `call` for at most `duration`, or until the reply's tools are
  /// interrupted. Cancels it once its timeout plus ``grace`` passed.
  private func follow(_ call: String, for duration: Duration) async throws -> Followed {
    let clock = ContinuousClock()
    let end = clock.now + duration
    while true {
      guard let current = try await find(call) else { return .ended("The call is gone.") }
      switch current.state {
      case .done:
        if let loaded = current.loaded, !loaded.isEmpty {
          // The next model request lists them (PLUGIN_ARCHITECTURE.md, Tool discovery).
          try await server.call(
            .conversationLoadedTools, ConversationToolsLoad(owner: owner, conversation: conversation, tools: loaded))
        }
        return .ended(current.output ?? "")
      case .cancelled:
        return .ended("The call was cancelled.")
      case .queued, .running:
        if let answer = await giveUp(current) { return .ended(answer) }
      }
      if clock.now >= end { return .running }
      if let interruption = AgentToolInterruption.current, await interruption.isRaised { return .interrupted }
      try await Task.sleep(for: Self.pollInterval)
    }
  }

  /// Cancels `current` and answers why when the computer never claimed it
  /// within ``claimWindow`` (``offline``) or it ran past its timeout plus
  /// ``grace`` (``lateAnswer``); nil while it may still be waited on.
  func giveUp(_ current: TunnelCallRecord) async -> String? {
    let at = now()
    let answer: String
    if current.state == .queued, at > current.created + Self.claimWindow * 1000 {
      Self.logger.notice(
        "tunnel call never claimed; the computer is offline",
        metadata: ["call": "\(current.call)", "device": "\(current.device)"])
      answer = Self.offline
    } else if at > current.created + (current.input.allowedSeconds + Self.grace) * 1000 {
      answer = Self.lateAnswer
    } else {
      return nil
    }
    await cancel(current.call)
    return answer
  }

  /// Waits until job `job` ends or `seconds` pass (docs/DATA.md, Background jobs).
  func wait(job: String, seconds: Int64) async throws -> String {
    guard let call = try await resolve(job) else { return Self.unknown(job) }
    let lead: String
    switch try await follow(call.call, for: .seconds(seconds)) {
    case .ended(let answer): return "Job `\(job)` ended:\n\(answer)"
    case .running: lead = "Job `\(job)` is still running"
    case .interrupted: lead = "Stopped waiting because the person sent a message; job `\(job)` is still running"
    }
    let current = try await find(call.call) ?? call
    let running = max(0, now() - current.created) / 1000
    return """
      \(lead) (\(running) seconds since it started). Output so far:
      \(Self.live(current.output))
      """
  }

  /// Stops job `job` and answers its output so far.
  func stop(job: String) async throws -> String {
    guard let call = try await resolve(job) else { return Self.unknown(job) }
    guard call.state == .queued || call.state == .running else {
      return "Job `\(job)` had already ended:\n\(call.output ?? "")"
    }
    await cancel(call.call)
    return "Stopped job `\(job)`. Output so far:\n\(Self.live(call.output))"
  }

  /// The conversation's script call that job `job` names.
  private func resolve(_ job: String) async throws -> TunnelCallRecord? {
    let owner = owner
    let conversation = conversation
    let calls = try await WorkerReads.read(database) { rows in
      try await rows.all(TunnelCallRecord.self, where: [.equals("owner", owner), .equals("conversation", conversation)])
    }
    let wanted = job.trimmingCharacters(in: CharacterSet(charactersIn: "` ")).lowercased()
    guard !wanted.isEmpty else { return nil }
    return calls.first { $0.isScriptCall && $0.call.hasPrefix(wanted) }
  }

  func find(_ call: String) async throws -> TunnelCallRecord? {
    let key = TunnelCallRecord.Key(owner: owner, call: call)
    return try await WorkerReads.read(database) { rows in try await rows.find(key) }
  }

  /// A job's name: its call's first 8 characters.
  static func job(_ call: String) -> String { String(call.prefix(8)) }

  /// The live output's last ``liveShown`` characters, or a line saying there is none yet.
  static func live(_ output: String?) -> String {
    guard let output, !output.isEmpty else { return "(nothing yet)" }
    guard output.count > liveShown else { return output }
    return "[… \(output.count - liveShown) earlier characters …]\n" + output.suffix(liveShown)
  }

  static func unknown(_ job: String) -> String {
    "There is no job `\(job)` in this conversation."
  }

  /// Tells the computer to stop `call`. It runs to its end even when the
  /// reply was stopped: the awaited task does not inherit the cancellation,
  /// which would otherwise refuse the write.
  func cancel(_ call: String) async {
    let cancellation = TunnelCallCancel(owner: owner, call: call, at: now())
    let server = server
    await Task {
      do { try await server.call(.tunnelCallCancel, cancellation) } catch {
        // The answer to the model is already decided; a call left queued is
        // deleted by the worker's prune, and the log says why it stayed.
        Self.logger.error("could not cancel a tunnel call", metadata: ["call": "\(call)", "error": "\(error)"])
      }
    }.value
  }

  private static let logger = Logger(label: "harmony.tunnel")
}
