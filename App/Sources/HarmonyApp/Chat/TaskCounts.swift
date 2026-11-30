import Foundation
import HarmonyClient
import HarmonyCore

/// What a conversation's tasks are doing, as "N running tasks" counts them
/// (docs/DATA.md, Tasks): a tool call or script that only waits on another
/// task (`wait_script` on a job, a script waiting on a sub-agent) is not
/// work of its own, so it counts as waiting, not as another running task.
struct TaskCounts: Equatable {
  /// Tasks doing work: running tool calls, scripts, monitors and sub-agents.
  var running: Int
  /// Tasks waiting on one of those.
  var waiting: Int

  init(jobs: [TunnelCallRecord], agents: [ConversationRecord], toolCalls: [MessagePart]) {
    let workingAgents = agents.filter { $0.runState != .idle }.count
    let activeJobs = jobs.filter(\.isActive)
    let waitingJobs = activeJobs.filter { Self.waitsOnAgents($0) && workingAgents > 0 }.count
    let runningCalls = toolCalls.filter { $0.state == .running }
    let waitingCalls = runningCalls.filter(Self.isWait).count
    running = activeJobs.count - waitingJobs + workingAgents + runningCalls.count - waitingCalls
    waiting = waitingJobs + waitingCalls
  }

  /// Whether anything is running or waiting.
  var isEmpty: Bool { running == 0 && waiting == 0 }

  /// "1 running task", "2 running tasks, waiting for 1", "Waiting for 1 task".
  var text: String {
    let tasks = running == 1 ? "1 running task" : "\(running) running tasks"
    switch (running, waiting) {
    case (_, 0): return tasks
    case (0, _): return waiting == 1 ? "Waiting for 1 task" : "Waiting for \(waiting) tasks"
    default: return "\(tasks), waiting for \(waiting)"
    }
  }

  /// Whether a tool call only waits on a background job.
  static func isWait(_ call: MessagePart) -> Bool { call.tool == waitScript }

  /// The job a `wait_script` call waits on, as the model named it.
  static func waitedJob(of call: MessagePart) -> String? {
    guard isWait(call) else { return nil }
    return call.fields?.first(where: { $0.name == "job" })?.value
      .trimmingCharacters(in: CharacterSet(charactersIn: "` "))
  }

  /// Whether a script waits on sub-agents (`HSR.agents.wait`).
  static func waitsOnAgents(_ job: TunnelCallRecord) -> Bool {
    job.input.script?.contains("agents.wait(") == true
  }

  /// The worker's tool that waits on a job (docs/DATA.md, Background jobs).
  static let waitScript = "wait_script"
}
